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

OUTPUT = sys.stdout

def emit(value):
    OUTPUT.write(json.dumps(value, ensure_ascii=False, allow_nan=False) + '\n')
    OUTPUT.flush()

def recognize_transcribe(model, audio, language, word_timestamps):
    if audio.size < model.config.processor_config.hop_length:
        return '', []
    options = dict(task='asr', language=language, max_tokens=512, verbose=False)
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
    parser.add_argument('--engine', choices=('nemotron', 'nemotronTranscribe'), default='nemotron')
    args = parser.parse_args()
    root = Path(args.runtime).resolve()
    scratch = Path(args.scratch_root).resolve(strict=True)
    # Never download models or inherit authentication in this local-only worker.
    os.environ['HF_HUB_OFFLINE'] = '1'
    os.environ['TRANSFORMERS_OFFLINE'] = '1'
    from ASRModels import state
    if not state(root, args.engine):
        raise RuntimeError('Nemotron model files are incomplete')
    transcribe = args.engine == 'nemotronTranscribe'
    with contextlib.redirect_stdout(sys.stderr):
        import numpy as np
        import mlx.core as mx
        from mlx_audio.stt import load
        model_path = root / 'models' / args.engine / 'files'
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
    emit({'type': 'ready'})
    for line in sys.stdin:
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
            audio = mx.array(samples)
            word_timestamps = request.get('word_timestamps', True)
            if transcribe:
                text, words = recognize_transcribe(model, audio, language, word_timestamps)
            else:
                result = model.generate(audio, language=language, verbose=False)
                text = result.text.strip()
                words = [
                    {'text': token.text, 'start': float(token.start), 'end': float(token.end)}
                    for sentence in getattr(result, 'sentences', ())
                    for token in sentence.tokens
                ] if word_timestamps else []
        emit({'type': 'text', 'id': request['id'], 'text': text, 'words': words})

if __name__ == '__main__':
    try:
        main()
    except BrokenPipeError:
        pass
    except Exception as error:
        emit({'type': 'error', 'message': str(error)[:500]})
        sys.exit(1)
