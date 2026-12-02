# coding: utf-8
"""Offline, bounded PCM-file recognition for Wenyi video preloading.

One model is loaded per job. Each request is acknowledged before the caller sends
another, so translation/checkpointing applies backpressure without dropping audio.
"""
import argparse
import contextlib
import json
import os
from pathlib import Path
import sys
import threading

OUTPUT = sys.stdout
OUTPUT_LOCK = threading.Lock()

def emit(value):
    with OUTPUT_LOCK:
        OUTPUT.write(json.dumps(value, ensure_ascii=False, allow_nan=False) + '\n')
        OUTPUT.flush()

def recognize_transcribe(model, audio, language, word_timestamps, prompt=None):
    if audio.size < model.config.processor_config.hop_length:
        return '', []
    options = dict(task='asr', language=language, max_tokens=512, verbose=False)
    if prompt:
        options['prompt'] = prompt
    try:
        result = model.generate(audio, word_timestamps=word_timestamps, **options)
    except ValueError as error:
        # A short or overlapping utterance can defeat CTC alignment even when ASR succeeds.
        # Retry the recognition without alignment and keep the original clip boundaries.
        alignment_errors = (
            'Unrepresentable alignment character:',
            'Alignment tokenizer produced IDs outside the CTC vocabulary',
            'Transcript cannot be CTC-aligned to the available speech frames',
            'No finite CTC alignment path for the transcript',
            'No diarization speaker matched transcript speaker',
            'Thai word timestamps require a word segmenter',
        )
        if not word_timestamps or not str(error).startswith(alignment_errors):
            raise
        result = model.generate(audio, word_timestamps=False, **options)
    if result.finish_reason == 'length':
        raise RuntimeError('Nemotron 3.5 Transcribe reached the output limit for this clip')
    words = [dict(text=word['text'], start=word['start'], end=word['end'])
             for word in (result.segments or [])]
    return result.text.strip(), words

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--runtime', required=True)
    parser.add_argument('--language', required=True)
    parser.add_argument('--scratch-root', required=True)
    parser.add_argument('--engine', choices=('nemotron', 'nemotronTranscribe', 'qwen06'), default='nemotron')
    args = parser.parse_args()
    root = Path(args.runtime).resolve()
    if args.engine == 'nemotronTranscribe':
        from NemotronModelGuard import LocalModelCheckFailed, LocalModelConflict, error_reply, exclusive_30b

        def stop_for_conflict(error):
            try:
                emit(error_reply(error))
            finally:
                # This worker can be inside a native inference call. Stop
                # its own process to release MLX memory and the lock.
                os._exit(1)

        try:
            with exclusive_30b(root, stop_for_conflict) as check:
                run_worker(args, root, check)
        except (LocalModelConflict, LocalModelCheckFailed) as error:
            emit(error_reply(error))
            sys.exit(1)
    else:
        run_worker(args, root)

def run_worker(args, root, check=None):
    scratch = Path(args.scratch_root).resolve(strict=True)
    # Never download models or inherit authentication in this local-only worker.
    os.environ['HF_HUB_OFFLINE'] = '1'
    os.environ['TRANSFORMERS_OFFLINE'] = '1'
    from ASRModels import state
    if not state(root, args.engine):
        raise RuntimeError('Local model files are incomplete')
    transcribe = args.engine == 'nemotronTranscribe'
    qwen = args.engine == 'qwen06'
    with contextlib.redirect_stdout(sys.stderr):
        import numpy as np
        model_path = root / 'models' / args.engine / 'files'
        if qwen:
            from mlx_qwen3_asr import load_model, transcribe as transcribe_qwen

            model, _ = load_model(str(model_path))
            language = args.language.replace('_', '-').split('-', 1)[0].lower()
        else:
            import mlx.core as mx
            from mlx_audio.stt import load

            if transcribe:
                model = load(model_path, strict=True)
                language = args.language.replace('_', '-').split('-', 1)[0].lower()
            else:
                from livecaption.languages import normalize_asr_language

                model = load(str(model_path))
                known = getattr(model, 'prompt_dictionary', None) or {}
                language = normalize_asr_language(args.language, known if known else None)
                if known and language not in known:
                    raise RuntimeError('This language is not supported by the Nemotron model')
    if check is not None:
        check()
    emit({'type': 'ready'})
    for line in sys.stdin:
        if check is not None:
            check()
        if len(line) > 16384:
            raise RuntimeError('Request is too large')
        request = json.loads(line)
        path = Path(request['file']).resolve(strict=True)
        if not path.is_relative_to(scratch) or path.suffix != '.f32':
            raise RuntimeError('Audio file must be inside the job directory')
        size = path.stat().st_size
        if not 0 < size <= 16000 * 16 * 4 or size % 4:
            raise RuntimeError('Invalid PCM size')
        samples = np.fromfile(path, dtype='<f4')
        if not np.isfinite(samples).all():
            raise RuntimeError('Invalid PCM samples')
        with contextlib.redirect_stdout(sys.stderr):
            word_timestamps = request.get('word_timestamps', True)
            if qwen:
                # Word alignment would require a separate model. Keep the VAD phrase's interval.
                result = transcribe_qwen(samples, model=model, language=language, return_timestamps=False)
                text, words = (result.text or '').strip(), []
            elif transcribe:
                text, words = recognize_transcribe(model, mx.array(samples), language, word_timestamps,
                                                   prompt=request.get('prompt'))
            else:
                result = model.generate(mx.array(samples), language=language, verbose=False)
                text = result.text.strip()
                words = [
                    {'text': token.text, 'start': float(token.start), 'end': float(token.end)}
                    for sentence in getattr(result, 'sentences', ())
                    for token in sentence.tokens
                ] if word_timestamps else []
        if check is not None:
            check()
        emit({'type': 'text', 'id': request['id'], 'text': text, 'words': words})

if __name__ == '__main__':
    try:
        main()
    except BrokenPipeError:
        pass
    except Exception as error:
        emit({'type': 'error', 'message': str(error)[:500]})
        sys.exit(1)
