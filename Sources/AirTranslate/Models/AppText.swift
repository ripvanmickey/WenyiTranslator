import Foundation
import Security

enum AppText {
    static var interfaceLocale: Locale { InterfaceLocalization.interfaceLocale }

    static func ui(_ chinese: String, _ english: String, _ japanese: String) -> String {
        InterfaceLocalization.ui(chinese, english, japanese)
    }

    static func localized(english: String, korean: String, chineseSimplified: String? = nil) -> String {
        localized(
            english: english,
            korean: korean,
            japanese: english,
            chineseSimplified: chineseSimplified ?? english
        )
    }

    static func localized(
        english: String,
        korean: String,
        japanese: String,
        chineseSimplified: String
    ) -> String {
        switch InterfaceLocalization.interfaceLanguage {
        case .english:
            english
        case .korean:
            korean
        case .japanese:
            japanese
        case .chineseSimplified:
            chineseSimplified
        }
    }

    static var appName: String { ui("闻译", "Wenyi", "聞訳") }
    static var appTagline: String {
        localized(
            english: "Live transcript translator",
            korean: "실시간 기록 번역",
            japanese: "リアルタイム記録翻訳",
            chineseSimplified: "实时转写翻译"
        )
    }
    static var readyToStartListening: String {
        localized(
            english: "Ready to start listening",
            korean: "듣기 시작할 준비가 됐어요",
            japanese: "リスニングを始める準備ができました",
            chineseSimplified: "已准备好开始聆听"
        )
    }
    static var startListening: String {
        localized(
            english: "Start Listening",
            korean: "듣기 시작",
            japanese: "リスニングを開始",
            chineseSimplified: "开始聆听"
        )
    }
    static var preparingToListen: String {
        localized(
            english: "Preparing to listen",
            korean: "듣기 준비 중",
            japanese: "リスニングを準備中",
            chineseSimplified: "正在准备聆听"
        )
    }
    static var finishingCapture: String {
        localized(
            english: "Finishing…",
            korean: "마무리 중…",
            japanese: "終了処理中…",
            chineseSimplified: "正在结束…"
        )
    }
    static var jumpToLatestCaptions: String {
        localized(
            english: "Jump to latest captions",
            korean: "최신 자막으로 이동",
            japanese: "最新の字幕へ移動",
            chineseSimplified: "跳转到最新字幕"
        )
    }
    static var followLatestCaptionsHint: String {
        localized(
            english: "Show the latest captions and follow new captions as they arrive.",
            korean: "최신 자막으로 이동하고 새 자막을 자동으로 따라갑니다.",
            japanese: "最新の字幕を表示し、新しい字幕を自動的に追います。",
            chineseSimplified: "显示最新字幕，并自动跟随新字幕。"
        )
    }
    static var showCaptionsOnly: String {
        localized(
            english: "Show captions only",
            korean: "자막만 보기",
            japanese: "字幕のみを表示",
            chineseSimplified: "仅显示字幕"
        )
    }
    static var showCaptionsOnlyDetail: String {
        localized(
            english: "Start or resume listening, then minimize the main window and show floating captions.",
            korean: "듣기를 시작하거나 재개한 뒤 메인 창을 최소화하고 플로팅 자막을 표시합니다.",
            japanese: "リスニングを開始または再開してから、メインウインドウを最小化し、フローティング字幕を表示します。",
            chineseSimplified: "开始或恢复聆听后，最小化主窗口并显示浮动字幕。"
        )
    }
    static var floatingCaptionModeChoiceTitle: String {
        localized(
            english: "Use floating captions only?",
            korean: "플로팅 자막 전용으로 볼까요?",
            japanese: "フローティング字幕のみで表示しますか？",
            chineseSimplified: "仅使用浮动字幕吗？"
        )
    }
    static var floatingCaptionModeChoiceDetail: String {
        localized(
            english: "Captions only starts or resumes listening, then minimizes the main window. If listening cannot start, the main window stays open. Turn off floating captions to restore it.",
            korean: "전용으로 보면 듣기를 시작하거나 재개한 뒤 메인 창을 최소화합니다. 시작하지 못하면 메인 창에서 원인을 확인할 수 있습니다. 플로팅 자막을 끄면 메인 창이 돌아옵니다.",
            japanese: "字幕専用にするとリスニングを開始または再開し、メインウインドウを最小化します。開始できない場合はメインウインドウで原因を確認できます。字幕をオフにすると元に戻ります。",
            chineseSimplified: "仅显示字幕会先开始或恢复聆听，再最小化主窗口。若无法开始，可在主窗口查看原因。关闭浮动字幕后将恢复主窗口。"
        )
    }
    static var useFloatingCaptionsOnly: String {
        localized(
            english: "Captions Only", korean: "전용으로 보기",
            japanese: "字幕のみ", chineseSimplified: "仅显示字幕"
        )
    }
    static var showCaptionsAlongsideMain: String {
        localized(
            english: "Show Both Windows", korean: "함께 보기",
            japanese: "両方を表示", chineseSimplified: "同时显示"
        )
    }
    static var permissionRequired: String {
        localized(
            english: "Permission required",
            korean: "권한이 필요합니다",
            japanese: "権限が必要です",
            chineseSimplified: "需要权限"
        )
    }
    static var languagePair: String {
        localized(
            english: "Language Pair",
            korean: "언어 조합",
            japanese: "言語ペア",
            chineseSimplified: "语言组合"
        )
    }
    static var volume: String {
        localized(
            english: "Volume",
            korean: "음량",
            japanese: "音量",
            chineseSimplified: "音量"
        )
    }
    static var lockedDuringCapture: String {
        localized(
            english: "Locked during capture",
            korean: "캡처 중 잠김",
            japanese: "キャプチャ中はロック中",
            chineseSimplified: "采集期间已锁定"
        )
    }
    static var lockedDuringSession: String {
        localized(
            english: "Locked during session",
            korean: "세션 중 잠김",
            japanese: "セッション中はロック中",
            chineseSimplified: "会话期间已锁定"
        )
    }
    static var voiceShort: String {
        localized(
            english: "Voice",
            korean: "음성",
            japanese: "音声",
            chineseSimplified: "朗读"
        )
    }
    static var turnVoiceOutputOn: String {
        localized(
            english: "Turn Voice Output On",
            korean: "음성 출력 켜기",
            japanese: "音声出力をオン",
            chineseSimplified: "开启译文朗读"
        )
    }
    static var turnVoiceOutputOff: String {
        localized(
            english: "Turn Voice Output Off",
            korean: "음성 출력 끄기",
            japanese: "音声出力をオフ",
            chineseSimplified: "关闭译文朗读"
        )
    }
    static var speakerLabelsOn: String {
        localized(
            english: "Speaker labels on",
            korean: "화자 라벨 켜짐",
            japanese: "話者ラベル オン",
            chineseSimplified: "说话人标签已开启"
        )
    }
    static var openAIAudio: String {
        localized(
            english: "OpenAI Audio", korean: "OpenAI 음성", japanese: "OpenAI 音声", chineseSimplified: "OpenAI 语音"
        )
    }
    static var openAIAudioDescription: String {
        localized(
            english: "Streams audio to the OpenAI API for translated or source-language captions.",
            korean: "음성을 OpenAI API로 보내 번역 자막 또는 원문 자막을 만듭니다.",
            japanese: "音声をOpenAI APIへ送り、翻訳字幕または原文字幕を作成します。",
            chineseSimplified: "将音频发送至 OpenAI API，生成翻译字幕或原文字幕。"
        )
    }
    static var ready: String { localized(english: "Ready", korean: "준비됨", japanese: "準備完了", chineseSimplified: "就绪") }
    static var stopped: String { localized(english: "Stopped", korean: "중지됨", japanese: "停止中", chineseSimplified: "已停止") }
    static var paused: String { localized(english: "Paused", korean: "일시정지됨", japanese: "一時停止中", chineseSimplified: "已暂停") }
    static var capture: String { localized(english: "Capture", korean: "캡처", japanese: "キャプチャ", chineseSimplified: "捕获") }
    static var start: String { localized(english: "Start", korean: "시작", japanese: "開始", chineseSimplified: "开始") }
    static var locateCurrentVideo: String { localized(english: "Locate current video", korean: "현재 동영상 자동 찾기", japanese: "現在の動画を自動検出", chineseSimplified: "自动定位当前视频") }
    static var stop: String { localized(english: "Stop", korean: "중지", japanese: "停止", chineseSimplified: "停止") }
    static var close: String { localized(english: "Close", korean: "닫기", japanese: "閉じる", chineseSimplified: "关闭") }
    static var cancel: String { localized(english: "Cancel", korean: "취소", japanese: "キャンセル", chineseSimplified: "取消") }
    static var pause: String { localized(english: "Pause", korean: "일시정지", japanese: "一時停止", chineseSimplified: "暂停") }
    static var resume: String { localized(english: "Resume", korean: "재개", japanese: "再開", chineseSimplified: "继续") }
    static var languages: String { localized(english: "Languages", korean: "언어", japanese: "言語", chineseSimplified: "语言") }
    static var from: String { localized(english: "From", korean: "원문", japanese: "原文", chineseSimplified: "原文") }
    static var to: String { localized(english: "To", korean: "번역", japanese: "翻訳", chineseSimplified: "译文") }
    static var autoDetectShort: String { localized(english: "Auto", korean: "자동", japanese: "自動", chineseSimplified: "自动") }
    static var autoDetectInput: String {
        localized(
            english: "Auto-detect input",
            korean: "입력 언어 자동 감지",
            japanese: "入力言語を自動検出",
            chineseSimplified: "自动检测输入语言"
        )
    }
    static var autoDetectionLanguageChangeTitle: String {
        localized(
            english: "New input language detected",
            korean: "새 입력 언어가 감지되었습니다",
            japanese: "新しい入力言語を検出しました",
            chineseSimplified: "检测到新的输入语言"
        )
    }
    static var startNewAutoDetectionSession: String {
        localized(
            english: "Start New Session",
            korean: "새 세션 시작",
            japanese: "新しいセッションを開始",
            chineseSimplified: "开始新会话"
        )
    }
    static var keepCurrentAutoDetectionLanguage: String {
        localized(
            english: "Keep Current Session",
            korean: "현재 세션 유지",
            japanese: "現在のセッションを維持",
            chineseSimplified: "保留当前会话"
        )
    }
    static var preferredLanguageShort: String { localized(english: "Pref.", korean: "선호", japanese: "優先", chineseSimplified: "首选") }
    static var preferredLanguage: String {
        localized(
            english: "Preferred language",
            korean: "선호 언어",
            japanese: "優先言語",
            chineseSimplified: "首选语言"
        )
    }
    static var swapLanguages: String { localized(english: "Swap Languages", korean: "언어 바꾸기", japanese: "言語を入れ替え", chineseSimplified: "交换语言") }
    static var model: String { localized(english: "Mode", korean: "처리 방식", japanese: "処理方式", chineseSimplified: "处理方式") }
    static var audioInputSource: String {
        localized(
            english: "Audio Input",
            korean: "오디오 입력",
            japanese: "オーディオ入力",
            chineseSimplified: "音频输入"
        )
    }
    static var systemAudioInput: String {
        localized(
            english: "Mac Audio",
            korean: "PC 소리",
            japanese: "Mac音声",
            chineseSimplified: "Mac 音频"
        )
    }
    static var microphoneInput: String {
        localized(
            english: "Microphone",
            korean: "마이크",
            japanese: "マイク",
            chineseSimplified: "麦克风"
        )
    }
    static var musicAppInput: String {
        localized(english: "Music", korean: "음악", japanese: "ミュージック", chineseSimplified: "音乐")
    }
    static var microphoneInputDevice: String {
        localized(
            english: "Input Device",
            korean: "입력 장치",
            japanese: "入力デバイス",
            chineseSimplified: "输入设备"
        )
    }
    static var systemDefaultMicrophone: String {
        localized(
            english: "System Default",
            korean: "시스템 기본값",
            japanese: "システム標準",
            chineseSimplified: "系统默认"
        )
    }
    static var modelStatusChecking: String { localized(english: "Checking", korean: "확인 중", japanese: "確認中", chineseSimplified: "正在检查") }
    static var modelStatusInstalled: String { localized(english: "Installed", korean: "설치됨", japanese: "インストール済み", chineseSimplified: "已安装") }
    static var modelStatusDownloadRequired: String { localized(english: "Download Needed", korean: "다운로드 필요", japanese: "ダウンロードが必要", chineseSimplified: "需要下载") }
    static var modelStatusDownloading: String { localized(english: "Downloading", korean: "다운로드 중", japanese: "ダウンロード中", chineseSimplified: "正在下载") }
    static var modelStatusUnsupported: String { localized(english: "Unsupported", korean: "미지원", japanese: "未対応", chineseSimplified: "不支持") }
    static var modelStatusUnavailable: String { localized(english: "Unavailable", korean: "사용 불가", japanese: "利用不可", chineseSimplified: "不可用") }
    static var modelStatusFailed: String { localized(english: "Check Failed", korean: "확인 실패", japanese: "確認失敗", chineseSimplified: "检查失败") }
    static var download: String { localized(english: "Download", korean: "다운로드", japanese: "ダウンロード", chineseSimplified: "下载") }
    static var downloadModelAssets: String {
        localized(
            english: "Download model assets",
            korean: "모델 자산 다운로드",
            japanese: "モデルリソースをダウンロード", chineseSimplified: "下载模型资源"
        )
    }
    static var requiredAssets: String { localized(english: "Required Assets", korean: "필요 자산", japanese: "必要なリソース", chineseSimplified: "所需资源") }
    static var speechLanguagePack: String {
        localized(
            english: "Speech Recognition Pack",
            korean: "음성 인식 언어팩",
            japanese: "音声認識パック", chineseSimplified: "语音识别资源包"
        )
    }
    static var translationLanguagePack: String {
        localized(
            english: "Translation Language Pack",
            korean: "번역 언어팩",
            japanese: "翻訳言語パック", chineseSimplified: "翻译语言包"
        )
    }
    static var openAIAPIKey: String { localized(english: "OpenAI API Key", korean: "OpenAI API 키", japanese: "OpenAI API キー", chineseSimplified: "OpenAI API 密钥") }
    static var openAIAPIKeyDescription: String {
        localized(
            english: "Enter your API key in the app. Wenyi stores it in macOS Keychain and uses it only for OpenAI audio translation and transcription.",
            korean: "앱에서 API 키를 입력하세요. Wenyi는 키를 macOS Keychain에 저장하고 OpenAI 음성 번역과 원문 전사에만 사용합니다.",
            japanese: "アプリでAPIキーを入力してください。聞訳はキーをmacOS Keychainに保存し、OpenAI音声翻訳と文字起こしにのみ使用します。",
            chineseSimplified: "请在应用中输入 API 密钥。闻译 会将密钥保存在 macOS 钥匙串 中，并且仅用于 OpenAI 语音翻译和转写。"
        )
    }
    static var openAIAPIKeyPlaceholder: String {
        localized(
            english: "Paste API key",
            korean: "API 키 붙여넣기",
            japanese: "APIキーを貼り付け",
            chineseSimplified: "粘贴 API 密钥"
        )
    }
    static var saveOpenAIAPIKey: String { localized(english: "Save API Key", korean: "API 키 저장", japanese: "APIキーを保存", chineseSimplified: "保存 API 密钥") }
    static var removeOpenAIAPIKey: String { localized(english: "Remove API Key", korean: "API 키 삭제", japanese: "APIキーを削除", chineseSimplified: "删除 API 密钥") }
    static var geminiAPIKeyPlaceholder: String {
        localized(
            english: "Paste Gemini API key",
            korean: "Gemini API 키 붙여넣기",
            japanese: "Gemini APIキーを貼り付け",
            chineseSimplified: "粘贴 Gemini API 密钥"
        )
    }
    static var saveGeminiAPIKey: String {
        localized(
            english: "Save Gemini API Key",
            korean: "Gemini API 키 저장",
            japanese: "Gemini APIキーを保存",
            chineseSimplified: "保存 Gemini API 密钥"
        )
    }
    static var removeGeminiAPIKey: String {
        localized(
            english: "Remove Gemini API Key",
            korean: "Gemini API 키 삭제",
            japanese: "Gemini APIキーを削除",
            chineseSimplified: "删除 Gemini API 密钥"
        )
    }
    static var metaAPIKeyPlaceholder: String {
        localized(
            english: "Paste Meta Model API key",
            korean: "Meta Model API 키 붙여넣기",
            japanese: "Meta Model APIキーを貼り付け",
            chineseSimplified: "粘贴 Meta Model API 密钥"
        )
    }
    static var saveMetaAPIKey: String {
        localized(
            english: "Save Meta Model API Key",
            korean: "Meta Model API 키 저장",
            japanese: "Meta Model APIキーを保存",
            chineseSimplified: "保存 Meta Model API 密钥"
        )
    }
    static var removeMetaAPIKey: String {
        localized(
            english: "Remove Meta Model API Key",
            korean: "Meta Model API 키 삭제",
            japanese: "Meta Model APIキーを削除",
            chineseSimplified: "删除 Meta Model API 密钥"
        )
    }
    static var openAIAPIKeySaved: String {
        localized(
            english: "OpenAI API key saved in Keychain.",
            korean: "OpenAI API 키가 Keychain에 저장되었습니다.",
            japanese: "OpenAI API キーをキーチェーンに保存しました。", chineseSimplified: "OpenAI API 密钥已保存到钥匙串。"
        )
    }
    static var openAIAPIKeyRemoved: String {
        localized(
            english: "OpenAI API key removed.",
            korean: "OpenAI API 키가 삭제되었습니다.",
            japanese: "OpenAI API キーを削除しました。", chineseSimplified: "OpenAI API 密钥已删除。"
        )
    }
    static var openAIAPIKeyConfigured: String {
        localized(
            english: "API key saved",
            korean: "API 키 저장됨",
            japanese: "APIキー保存済み",
            chineseSimplified: "API 密钥 已保存"
        )
    }
    static var openAIAPIKeyNotConfigured: String {
        localized(
            english: "API key required",
            korean: "API 키 필요",
            japanese: "APIキーが必要",
            chineseSimplified: "需要 API 密钥"
        )
    }
    static var openAIAPIKeyMissing: String {
        localized(
            english: "Add an OpenAI API key in Settings before using OpenAI Translation.",
            korean: "OpenAI 번역을 사용하려면 설정에서 OpenAI API 키를 먼저 입력하세요.",
            japanese: "OpenAI 翻訳を使うには、設定で API キーを追加してください。", chineseSimplified: "使用 OpenAI 翻译前，请先在设置中添加 OpenAI API 密钥。"
        )
    }
    static var geminiAPIKey: String { localized(english: "Gemini API Key", korean: "Gemini API 키", japanese: "Gemini API キー", chineseSimplified: "Gemini API 密钥") }
    static var geminiAPIKeyDescription: String {
        localized(
            english: "Wenyi stores this key in macOS Keychain and uses it for Gemini Live or selected Gemini speech output.",
            korean: "Wenyi는 이 키를 macOS Keychain에 저장하고 Gemini Live 또는 선택한 Gemini 음성 출력에 사용합니다.",
            japanese: "聞訳はこのキーをmacOS Keychainに保存し、Gemini Liveまたは選択したGemini音声出力に使用します。",
            chineseSimplified: "闻译 会将此密钥存储在 macOS 钥匙串 中，并用于 Gemini Live 或所选 Gemini 语音输出。"
        )
    }
    static var geminiAPIKeySaved: String {
        localized(
            english: "Gemini API key saved in Keychain.",
            korean: "Gemini API 키가 Keychain에 저장되었습니다.",
            japanese: "Gemini API キーをキーチェーンに保存しました。", chineseSimplified: "Gemini API 密钥已保存到钥匙串。"
        )
    }
    static var geminiAPIKeyRemoved: String {
        localized(
            english: "Gemini API key removed.",
            korean: "Gemini API 키가 삭제되었습니다.",
            japanese: "Gemini API キーを削除しました。", chineseSimplified: "Gemini API 密钥已删除。"
        )
    }
    static var geminiAPIKeyConfigured: String {
        localized(
            english: "Gemini API key saved",
            korean: "Gemini API 키 저장됨",
            japanese: "Gemini APIキー保存済み",
            chineseSimplified: "Gemini API 密钥 已保存"
        )
    }
    static var geminiAPIKeyNotConfigured: String {
        localized(
            english: "Gemini API key required",
            korean: "Gemini API 키 필요",
            japanese: "Gemini APIキーが必要",
            chineseSimplified: "需要 Gemini API 密钥"
        )
    }
    static var geminiAPIKeyMissing: String {
        localized(
            english: "Add a Gemini API key in Settings before using Gemini Live.",
            korean: "Gemini Live를 사용하려면 설정에서 Gemini API 키를 먼저 입력하세요.",
            japanese: "Gemini Liveを使用する前に、設定でGemini APIキーを追加してください。",
            chineseSimplified: "使用 Gemini Live 前，请先在设置中添加 Gemini API 密钥。"
        )
    }
    static var geminiTTSAPIKeyMissing: String {
        localized(
            english: "Add a Gemini API key in Settings to use Gemini speech output.",
            korean: "Gemini 음성 출력을 사용하려면 설정에서 Gemini API 키를 입력하세요.",
            japanese: "Gemini音声出力を使用するには、設定でGemini APIキーを追加してください。",
            chineseSimplified: "要使用 Gemini 语音输出，请先在设置中添加 Gemini API 密钥。"
        )
    }
    static var geminiSpeechOutputFailed: String {
        localized(
            english: "Gemini speech output failed. Check the API key and network connection.",
            korean: "Gemini 음성 출력에 실패했습니다. API 키와 네트워크 연결을 확인하세요.",
            japanese: "Gemini音声出力に失敗しました。APIキーとネットワーク接続を確認してください。",
            chineseSimplified: "Gemini 语音输出失败。请检查 API 密钥 和网络连接。"
        )
    }
    static var metaAPIKey: String {
        localized(
            english: "Meta Model API Key",
            korean: "Meta Model API 키",
            japanese: "Meta Model APIキー",
            chineseSimplified: "Meta Model API 密钥"
        )
    }
    static var metaAPIKeyDescription: String {
        localized(
            english: "Wenyi stores this key in macOS Keychain and uses it only for Meta Scribe.",
            korean: "Wenyi는 이 키를 macOS Keychain에 저장하고 Meta 스크라이브에만 사용합니다.",
            japanese: "聞訳はこのキーをmacOS Keychainに保存し、Meta Scribeでのみ使用します。",
            chineseSimplified: "闻译 会将此密钥存储在 macOS 钥匙串 中，并且仅用于 Meta Scribe。"
        )
    }
    static var replaceSavedMetaAPIKeyDescription: String {
        localized(
            english: "A Meta Model key is saved in macOS Keychain. Enter and save a new key to replace it.",
            korean: "Meta Model 키가 macOS Keychain에 저장되어 있습니다. 새 키를 입력하고 저장하면 교체됩니다.",
            japanese: "Meta ModelキーはmacOS Keychainに保存済みです。新しいキーを入力して保存すると置き換えます。",
            chineseSimplified: "Meta Model 密钥已保存在 macOS 钥匙串 中。输入并保存新密钥即可替换。"
        )
    }
    static var metaAPIKeySaved: String {
        localized(
            english: "Meta Model API key saved in Keychain.",
            korean: "Meta Model API 키가 Keychain에 저장되었습니다.",
            japanese: "Meta Model APIキーをKeychainに保存しました。",
            chineseSimplified: "Meta Model API 密钥 已保存到 钥匙串。"
        )
    }
    static var metaAPIKeyRemoved: String {
        localized(
            english: "Meta Model API key removed.",
            korean: "Meta Model API 키가 삭제되었습니다.",
            japanese: "Meta Model APIキーを削除しました。",
            chineseSimplified: "Meta Model API 密钥 已删除。"
        )
    }
    static var metaAPIKeyConfigured: String {
        localized(
            english: "Meta Model API key saved",
            korean: "Meta Model API 키 저장됨",
            japanese: "Meta Model APIキー保存済み",
            chineseSimplified: "Meta Model API 密钥 已保存"
        )
    }
    static var metaAPIKeyNotConfigured: String {
        localized(
            english: "Meta Model API key required",
            korean: "Meta Model API 키 필요",
            japanese: "Meta Model APIキーが必要",
            chineseSimplified: "需要 Meta Model API 密钥"
        )
    }
    static var metaAPIKeyMissing: String {
        localized(
            english: "Add a Meta Model API key in Settings before using Meta Scribe.",
            korean: "Meta 스크라이브를 사용하려면 설정에서 Meta Model API 키를 먼저 입력하세요.",
            japanese: "Meta Scribeを使用する前に、設定でMeta Model APIキーを追加してください。",
            chineseSimplified: "使用 Meta Scribe 前，请先在设置中添加 Meta Model API 密钥。"
        )
    }
    static var startBlockedLocalAssetsChecking: String {
        localized(
            english: "Still checking local language assets. Try again in a moment.",
            korean: "로컬 언어 자산을 아직 확인하는 중입니다. 잠시 후 다시 시작하세요.",
            japanese: "ローカル言語リソースを確認中です。しばらくしてからお試しください。", chineseSimplified: "正在检查本地语言资源，请稍后重试。"
        )
    }
    static var startBlockedLocalAssetsDownloadRequired: String {
        localized(
            english: "Download the required language assets before starting.",
            korean: "시작하기 전에 필요한 언어 자산을 다운로드하세요.",
            japanese: "開始する前に必要な言語リソースをダウンロードしてください。", chineseSimplified: "请先下载所需语言资源，再开始监听。"
        )
    }
    static func startBlockedLocalAssetsUnavailable(_ detail: String) -> String {
        localized(
            english: "Required language assets are unavailable: \(detail)",
            korean: "필요한 언어 자산을 사용할 수 없습니다: \(detail)",
            japanese: "必要な言語リソースを利用できません：\(detail)", chineseSimplified: "所需语言资源不可用：\(detail)"
        )
    }
    static var openAIAPIKeyRequiredForGPTMode: String {
        localized(
            english: "Enter an OpenAI API key to use OpenAI audio translation or transcription.",
            korean: "OpenAI 음성 번역 또는 원문 전사를 사용하려면 OpenAI API 키를 입력하세요.",
            japanese: "OpenAI音声翻訳または文字起こしを使うにはOpenAI APIキーを入力してください。",
            chineseSimplified: "要使用 OpenAI 语音翻译或转写，请输入 OpenAI API 密钥。"
        )
    }
    static var openAIAPIKeyEmpty: String {
        localized(
            english: "Enter an OpenAI API key before saving.",
            korean: "저장하기 전에 OpenAI API 키를 입력하세요.",
            japanese: "保存する前に OpenAI API キーを入力してください。", chineseSimplified: "请先输入 OpenAI API 密钥，再保存。"
        )
    }
    static var openAIAPIKeyInvalidStoredValue: String {
        localized(
            english: "The stored OpenAI API key could not be read.",
            korean: "저장된 OpenAI API 키를 읽을 수 없습니다.",
            japanese: "保存済みの OpenAI API キーを読み込めませんでした。", chineseSimplified: "无法读取已保存的 OpenAI API 密钥。"
        )
    }
    static var geminiAPIKeyEmpty: String {
        localized(
            english: "Enter a Gemini API key before saving.",
            korean: "저장하기 전에 Gemini API 키를 입력하세요.",
            japanese: "保存する前に Gemini API キーを入力してください。", chineseSimplified: "请先输入 Gemini API 密钥，再保存。"
        )
    }
    static var geminiAPIKeyInvalidStoredValue: String {
        localized(
            english: "The stored Gemini API key could not be read.",
            korean: "저장된 Gemini API 키를 읽을 수 없습니다.",
            japanese: "保存済みの Gemini API キーを読み込めませんでした。", chineseSimplified: "无法读取已保存的 Gemini API 密钥。"
        )
    }
    static var metaAPIKeyEmpty: String {
        localized(
            english: "Enter a Meta Model API key before saving.",
            korean: "저장하기 전에 Meta Model API 키를 입력하세요.",
            japanese: "保存する前にMeta Model APIキーを入力してください。",
            chineseSimplified: "保存前请输入 Meta Model API 密钥。"
        )
    }
    static var metaAPIKeyInvalidStoredValue: String {
        localized(
            english: "The stored Meta Model API key could not be read.",
            korean: "저장된 Meta Model API 키를 읽을 수 없습니다.",
            japanese: "保存されたMeta Model APIキーを読み取れませんでした。",
            chineseSimplified: "无法读取已保存的 Meta Model API 密钥。"
        )
    }
    static var appleProcessingMode: String { localized(english: "Local Mode", korean: "로컬 모드", japanese: "ローカルモード", chineseSimplified: "本地模型") }
    static var onDeviceRecognitionMode: String { localized(english: "On-device recognition", korean: "기기 내 음성 인식", japanese: "端末内認識", chineseSimplified: "本地 ASR") }
    static var appleProcessingModeDescription: String {
        localized(
            english: "The default local workflow. Keep this as the base, then add OpenAI Realtime below only when needed.",
            korean: "기본 로컬 처리 흐름입니다. 이 설정을 기준으로 두고, 필요한 경우 아래 OpenAI Realtime만 추가하세요.",
            japanese: "標準のローカル処理です。必要な場合は下で OpenAI Realtime を追加してください。", chineseSimplified: "默认使用本地处理，需要时再开启下方的 OpenAI 实时翻译。"
        )
    }
    static var gptModels: String { localized(english: "OpenAI Realtime", korean: "OpenAI Realtime", japanese: "OpenAI Realtime", chineseSimplified: "OpenAI Realtime") }
    static var geminiModels: String {
        localized(
            english: "Gemini Live",
            korean: "Gemini Live",
            japanese: "Gemini Live",
            chineseSimplified: "Gemini Live"
        )
    }
    static var metaScribe: String {
        localized(
            english: "Meta Scribe",
            korean: "Meta 스크라이브",
            japanese: "Meta Scribe",
            chineseSimplified: "Meta Scribe"
        )
    }
    static var metaScribeDetail: String {
        localized(
            english: "Muse Voice Transcribe · realtime transcription with speaker labels, 25 languages with code-switching",
            korean: "Muse Voice Transcribe · 화자 라벨과 코드 스위칭을 지원하는 25개 언어 실시간 전사",
            japanese: "Muse Voice Transcribe · 話者ラベルとコードスイッチング対応の25言語リアルタイム文字起こし",
            chineseSimplified: "Muse Voice Transcribe · 支持说话人标签与语码转换的 25 种语言实时转写"
        )
    }
    static func speakerLabel(_ label: String) -> String {
        localized(
            english: "Speaker \(label)",
            korean: "화자 \(label)",
            japanese: "話者 \(label)",
            chineseSimplified: "说话人 \(label)"
        )
    }
    static var geminiTranslationModel: String {
        localized(
            english: "Gemini Live Model",
            korean: "Gemini Live 모델",
            japanese: "Gemini Liveモデル",
            chineseSimplified: "Gemini Live 模型"
        )
    }
    static var gptTranscriptionModel: String {
        localized(
            english: "Transcription",
            korean: "전사",
            japanese: "文字起こし",
            chineseSimplified: "转写"
        )
    }
    static var gptTranscriptionMode: String {
        localized(
            english: "GPT Transcription",
            korean: "GPT 전사",
            japanese: "GPT文字起こし",
            chineseSimplified: "GPT 转写"
        )
    }
    static var gptTranscriptionModeDescription: String {
        localized(
            english: "Streams 24 kHz audio to gpt-live-transcribe for source-language captions only.",
            korean: "24kHz 오디오를 gpt-live-transcribe로 전송해 원문 자막만 만듭니다.",
            japanese: "24 kHz音声をgpt-live-transcribeに送信し、原文字幕のみを作成します。",
            chineseSimplified: "将 24 kHz 音频传输至 gpt-live-transcribe，仅生成原文字幕。"
        )
    }
    static var gptTranscriptionSourceOnly: String {
        localized(
            english: "Source transcription only",
            korean: "원문 전사만",
            japanese: "原文文字起こしのみ",
            chineseSimplified: "仅原文转写"
        )
    }
    static let gptModelsDescription = openAIAudioDescription
    static var geminiModelsDescription: String {
        localized(
            english: "Gemini Live streams audio directly to Gemini and shows source-only or translated captions for the selected mode.",
            korean: "Gemini Live는 오디오를 Gemini로 직접 스트리밍하고 선택한 모드에 따라 원문 또는 번역 자막을 표시합니다.",
            japanese: "Gemini Liveは音声をGeminiへ直接ストリーミングし、選択したモードに応じて原文または翻訳字幕を表示します。",
            chineseSimplified: "Gemini Live 会将音频直接传输到 Gemini，并根据所选模式显示原文或翻译字幕。"
        )
    }
    static var openAINativeOutput: String {
        localized(
            english: "OpenAI native output",
            korean: "OpenAI 본연의 출력",
            japanese: "OpenAIネイティブ出力",
            chineseSimplified: "OpenAI 原生输出"
        )
    }
    static var openAINativeOutputDescription: String {
        localized(
            english: "Transcript cleanup is disabled in OpenAI audio so the realtime API output is shown as-is.",
            korean: "OpenAI 음성에서는 실시간 API 결과를 그대로 보여주도록 기록 다듬기를 사용하지 않습니다.",
            japanese: "OpenAI音声ではリアルタイムAPIの出力をそのまま表示するため、記録の整形は使いません。",
            chineseSimplified: "OpenAI 语音会直接显示实时 API 输出，不使用记录润色。"
        )
    }
    static var openAILanguageModeDescription: String {
        localized(
            english: "OpenAI detects the input language and translates it to your preferred language.",
            korean: "OpenAI가 입력 언어를 자동 감지하고 선호 언어로 번역합니다.",
            japanese: "OpenAIが入力言語を自動検出し、優先言語へ翻訳します。",
            chineseSimplified: "OpenAI 会自动检测输入语言并翻译为首选语言。"
        )
    }
    static var appleAutoLanguageModeDescription: String {
        localized(
            english: "Apple Speech listens with installed supported language models and translates from the detected source language.",
            korean: "Apple Speech가 설치된 지원 언어 모델로 듣고 감지된 원문 언어에서 번역합니다.",
            japanese: "Apple Speechがインストール済みの対応言語モデルで聞き取り、検出した原文言語から翻訳します。",
            chineseSimplified: "Apple Speech 会使用已安装的受支持语言模型收听，并从检测到的原文语言翻译。"
        )
    }
    static var appleAutoLanguageModeUnavailableDescription: String {
        localized(
            english: "Auto-detect input is temporarily disabled and will be improved in a future update.",
            korean: "입력 언어 자동 감지는 잠시 비활성화되어 있으며 추후 업데이트에서 개선될 예정입니다.",
            japanese: "入力言語の自動検出は一時的に無効化されており、今後のアップデートで改善予定です。",
            chineseSimplified: "输入语言自动检测已暂时停用，将在后续更新中改进。"
        )
    }
    static var appleAutoLanguageModeUnavailableToast: String {
        localized(
            english: "Auto-detect input will be improved in a future update.",
            korean: "입력 언어 자동 감지는 추후 업데이트에서 개선될 예정입니다.",
            japanese: "入力言語の自動検出は今後のアップデートで改善予定です。",
            chineseSimplified: "输入语言自动检测将在后续更新中改进。"
        )
    }
    static var translatedVoiceOutput: String {
        localized(
            english: "GPT translated voice",
            korean: "GPT 번역 음성",
            japanese: "翻訳音声",
            chineseSimplified: "译文语音"
        )
    }
    static var translatedVoiceOutputDescription: String {
        localized(
            english: "Play OpenAI's translated audio stream directly.",
            korean: "OpenAI 번역 음성 스트림을 직접 재생합니다.",
            japanese: "OpenAIの翻訳音声ストリームを直接再生します。",
            chineseSimplified: "直接播放 OpenAI 翻译语音流。"
        )
    }
    static var openAIAPIKeyPlatformPrompt: String {
        localized(
            english: "No API key yet?",
            korean: "API 키가 없다면",
            japanese: "APIキーがない場合",
            chineseSimplified: "还没有 API 密钥？"
        )
    }
    static var openAIAPIKeyPlatformLink: String {
        localized(
            english: "Open OpenAI API Platform",
            korean: "OpenAI API 플랫폼 열기",
            japanese: "OpenAI API Platformを開く",
            chineseSimplified: "打开 OpenAI API 平台"
        )
    }
    static var geminiAPIKeyPlatformPrompt: String {
        localized(
            english: "Need a key?",
            korean: "키가 필요하신가요?",
            japanese: "キーが必要ですか？",
            chineseSimplified: "需要 key 吗？"
        )
    }
    static var geminiAPIKeyPlatformLink: String {
        localized(
            english: "Open Google AI Studio",
            korean: "Google AI Studio 열기",
            japanese: "Google AI Studioを開く",
            chineseSimplified: "打开 Google AI Studio"
        )
    }
    static var metaAPIKeyPlatformPrompt: String {
        localized(
            english: "Need a key?",
            korean: "키가 필요하신가요?",
            japanese: "キーが必要ですか？",
            chineseSimplified: "需要 key 吗？"
        )
    }
    static var metaAPIKeyPlatformLink: String {
        localized(
            english: "Open Meta Developer Dashboard",
            korean: "Meta 개발자 대시보드 열기",
            japanese: "Meta開発者ダッシュボードを開く",
            chineseSimplified: "打开 Meta 开发者控制台"
        )
    }
    static var openAIRealtimeTranslationOnlySource: String {
        localized(
            english: "OpenAI realtime translation",
            korean: "OpenAI 실시간 번역",
            japanese: "OpenAI リアルタイム翻訳", chineseSimplified: "OpenAI 实时翻译"
        )
    }
    static var geminiLiveTranslationSource: String {
        localized(
            english: "Gemini Live input audio",
            korean: "Gemini Live 입력 오디오",
            japanese: "Gemini Live の入力音声", chineseSimplified: "Gemini Live 音频输入"
        )
    }
    static var output: String { localized(english: "Output", korean: "출력", japanese: "出力", chineseSimplified: "输出") }
    static var outputMode: String { localized(english: "Output Mode", korean: "출력 모드", japanese: "出力モード", chineseSimplified: "字幕输出") }
    static var transcribeOnly: String {
        localized(
            english: "Transcribe Only",
            korean: "전사만",
            japanese: "文字起こしのみ",
            chineseSimplified: "仅转写"
        )
    }
    static var transcriptionSettings: String {
        localized(
            english: "Transcription Settings",
            korean: "전사 설정",
            japanese: "文字起こし設定",
            chineseSimplified: "转写设置"
        )
    }
    static var translationSettings: String { localized(english: "Translation Settings", korean: "번역 설정", japanese: "翻訳設定", chineseSimplified: "翻译设置") }
    static var configureTranslationSettings: String {
        localized(
            english: "Configure Translation Settings",
            korean: "번역 설정 구성",
            japanese: "翻訳を設定", chineseSimplified: "配置翻译设置"
        )
    }
    static var transcript: String { localized(english: "Transcript", korean: "기록", japanese: "記録", chineseSimplified: "记录") }
    static var liveOutput: String { localized(english: "Live Output", korean: "실시간 출력", japanese: "リアルタイム出力", chineseSimplified: "实时输出") }
    static var liveTranslation: String {
        localized(
            english: "LIVE Translation",
            korean: "LIVE 번역",
            japanese: "LIVE翻訳",
            chineseSimplified: "实时翻译"
        )
    }
    static var library: String { localized(english: "Library", korean: "저장소", japanese: "ライブラリ", chineseSimplified: "资料库") }
    static var dubbing: String { localized(english: "Dubbing", korean: "더빙", japanese: "音声出力", chineseSimplified: "配音") }
    static var voiceOutput: String { localized(english: "Voice Output", korean: "음성 출력", japanese: "音声出力", chineseSimplified: "译文朗读") }
    static var menuBarTitle: String { localized(english: "Captions", korean: "자막", japanese: "字幕", chineseSimplified: "字幕") }
    static var captionDisplayMode: String {
        localized(
            english: "Caption Mode", korean: "자막 모드", japanese: "字幕モード", chineseSimplified: "字幕模式"
        )
    }
    static var makeCaptionTextSmaller: String {
        localized(
            english: "Smaller Text", korean: "글자 작게", japanese: "文字を小さく", chineseSimplified: "缩小文字"
        )
    }
    static var makeCaptionTextLarger: String {
        localized(
            english: "Larger Text", korean: "글자 크게", japanese: "文字を大きく", chineseSimplified: "放大文字"
        )
    }
    static var menuBarRunningTitle: String { localized(english: "Live", korean: "기록 중", japanese: "ライブ", chineseSimplified: "实时") }
    static var menuBarPausedTitle: String { localized(english: "Paused", korean: "일시정지", japanese: "一時停止中", chineseSimplified: "已暂停") }
    static var floatingCaptions: String { localized(english: "Floating Captions", korean: "플로팅 자막", japanese: "フローティング字幕", chineseSimplified: "悬浮字幕") }
    static var showFloatingCaptions: String {
        localized(
            english: "Show Floating Captions",
            korean: "플로팅 자막 보기",
            japanese: "フローティング字幕を表示",
            chineseSimplified: "显示悬浮字幕"
        )
    }
    static var floatingCaptionPowerOn: String { localized(english: "ON", korean: "켜짐", japanese: "オン", chineseSimplified: "开启") }
    static var floatingCaptionPowerOff: String { localized(english: "OFF", korean: "꺼짐", japanese: "オフ", chineseSimplified: "关闭") }
    static var captionsWindow: String { localized(english: "Caption Window", korean: "자막 창", japanese: "字幕ウィンドウ", chineseSimplified: "字幕窗口") }
    static var hideFloatingCaptions: String {
        localized(
            english: "Hide Floating Captions",
            korean: "플로팅 자막 숨기기",
            japanese: "フローティング字幕を隠す",
            chineseSimplified: "隐藏悬浮字幕"
        )
    }
    static var openMainWindow: String {
        localized(
            english: "Open Main Window", korean: "메인 창 열기", japanese: "メインウインドウを開く", chineseSimplified: "打开主窗口"
        )
    }
    static var openAirTranslate: String {
        localized(
            english: "Open Wenyi",
            korean: "Wenyi 열기",
            japanese: "聞訳を開く",
            chineseSimplified: "打开 闻译"
        )
    }
    static var mainWindow: String {
        localized(
            english: "Main window",
            korean: "메인 윈도우",
            japanese: "メインウインドウ",
            chineseSimplified: "主窗口"
        )
    }
    static var selected: String {
        localized(
            english: "Selected",
            korean: "선택됨",
            japanese: "選択中",
            chineseSimplified: "已选择"
        )
    }
    static var captionStyle: String {
        localized(
            english: "Caption Style",
            korean: "자막 스타일",
            japanese: "字幕スタイル",
            chineseSimplified: "字幕样式"
        )
    }
    static var size: String {
        localized(
            english: "Size",
            korean: "크기",
            japanese: "サイズ",
            chineseSimplified: "大小"
        )
    }
    static var lines: String {
        localized(
            english: "Lines",
            korean: "줄 수",
            japanese: "行数",
            chineseSimplified: "行数"
        )
    }
    static var stability: String {
        localized(
            english: "Stability",
            korean: "안정화",
            japanese: "安定化",
            chineseSimplified: "稳定"
        )
    }
    static var settings: String {
        localized(
            english: "Settings",
            korean: "설정",
            japanese: "設定",
            chineseSimplified: "设置"
        )
    }
    static var openSettings: String {
        localized(
            english: "Open Settings",
            korean: "설정 열기",
            japanese: "設定を開く",
            chineseSimplified: "打开设置"
        )
    }
    static var quit: String {
        localized(
            english: "Quit",
            korean: "종료",
            japanese: "終了",
            chineseSimplified: "退出"
        )
    }
    static var quitAirTranslate: String {
        localized(
            english: "Quit Wenyi",
            korean: "Wenyi 종료",
            japanese: "聞訳を終了",
            chineseSimplified: "退出 闻译"
        )
    }
    static var both: String {
        localized(
            english: "Both",
            korean: "원문+번역",
            japanese: "両方",
            chineseSimplified: "两者"
        )
    }
    static var floatingDisplay: String { localized(english: "Floating Display", korean: "플로팅 표시", japanese: "フローティング表示", chineseSimplified: "悬浮字幕内容") }
    static var floatingDisplayDescription: String {
        localized(
            english: "Choose what appears in the detachable floating caption window.",
            korean: "따로 띄우는 플로팅 자막 창에 표시할 내용을 선택합니다.",
            japanese: "フローティング字幕ウィンドウに表示する内容を選びます。", chineseSimplified: "选择独立悬浮字幕窗口中显示的内容。"
        )
    }
    static var floatingTextSize: String { localized(english: "Floating Text Size", korean: "플로팅 글자 크기", japanese: "フローティング字幕の文字サイズ", chineseSimplified: "悬浮字幕字号") }
    static var floatingCustomTextSize: String {
        localized(
            english: "Custom Text Size",
            korean: "사용자 지정 글자 크기",
            japanese: "カスタム文字サイズ",
            chineseSimplified: "自定义文字大小"
        )
    }
    static var floatingColorCode: String {
        localized(
            english: "color code", korean: "색상 코드", japanese: "カラーコード", chineseSimplified: "颜色代码"
        )
    }
    static var applyFloatingColor: String {
        localized(
            english: "Apply", korean: "적용", japanese: "適用", chineseSimplified: "应用"
        )
    }
    static var floatingTextColor: String {
        localized(
            english: "Caption Text Color",
            korean: "자막 글자 색상",
            japanese: "字幕テキストカラー",
            chineseSimplified: "字幕文字颜色"
        )
    }
    static var floatingBackgroundColor: String {
        localized(
            english: "Caption Background Color",
            korean: "자막 배경 색상",
            japanese: "字幕背景カラー",
            chineseSimplified: "字幕背景颜色"
        )
    }
    static var floatingBackgroundOpacity: String {
        localized(
            english: "Background Opacity",
            korean: "배경 불투명도",
            japanese: "背景の不透明度",
            chineseSimplified: "背景不透明度"
        )
    }
    static var resetFloatingCaptionAppearance: String {
        localized(
            english: "Reset Appearance",
            korean: "외형 초기화",
            japanese: "外観をリセット",
            chineseSimplified: "重置外观"
        )
    }
    static var resetFloatingCaptionSize: String {
        localized(
            english: "Reset Window Size",
            korean: "창 크기 초기화",
            japanese: "ウインドウサイズをリセット",
            chineseSimplified: "重置窗口大小"
        )
    }
    static var floatingCaptionDragHandle: String {
        localized(
            english: "Floating caption drag handle",
            korean: "플로팅 자막 드래그 핸들",
            japanese: "フローティング字幕ドラッグハンドル",
            chineseSimplified: "悬浮字幕拖动手柄"
        )
    }
    static var floatingCaptionResizeHandle: String {
        localized(
            english: "Floating caption resize handle",
            korean: "플로팅 자막 크기 조절 핸들",
            japanese: "フローティング字幕リサイズハンドル",
            chineseSimplified: "悬浮字幕大小调整手柄"
        )
    }
    static var floatingLineCount: String { localized(english: "Floating Lines", korean: "플로팅 표시 줄 수", japanese: "フローティング字幕の行数", chineseSimplified: "悬浮字幕行数") }
    static var originalOnly: String { localized(english: "Original", korean: "원문", japanese: "原文", chineseSimplified: "原文") }
    static var originalAndTranslation: String { localized(english: "Original + Translation", korean: "원문 + 번역", japanese: "原文 + 翻訳", chineseSimplified: "原文 + 译文") }
    static var translationOnly: String { localized(english: "Translation", korean: "번역", japanese: "翻訳", chineseSimplified: "译文") }
    static var textSizeSmall: String { localized(english: "Small", korean: "작게", japanese: "小", chineseSimplified: "小") }
    static var textSizeMedium: String { localized(english: "Medium", korean: "보통", japanese: "中", chineseSimplified: "中") }
    static var textSizeLarge: String { localized(english: "Large", korean: "크게", japanese: "大", chineseSimplified: "大") }
    static var textSizeExtraLarge: String { localized(english: "Extra Large", korean: "아주 크게", japanese: "特大", chineseSimplified: "特大") }
    static var captionStability: String { localized(english: "Caption Stability", korean: "자막 안정화", japanese: "字幕の安定化", chineseSimplified: "字幕稳定") }
    static var captionStabilityDescription: String {
        localized(
            english: "Holds already-shown captions longer before a rewrite replaces them. Steadier settings shake less but react a little later.",
            korean: "이미 보인 자막을 재작성으로 바꾸기 전에 더 오래 유지합니다. 안정 쪽일수록 덜 흔들리지만 반응이 조금 늦어집니다.",
            japanese: "表示済みの字幕を書き換えで置き換える前に、より長く保持します。安定側ほど揺れが減り、反応は少し遅くなります。",
            chineseSimplified: "在重写替换之前更长时间地保留已显示的字幕。越稳定抖动越少，但反应会稍慢。"
        )
    }
    static var captionStabilityResponsive: String { localized(english: "Responsive", korean: "빠름", japanese: "即応", chineseSimplified: "灵敏") }
    static var captionStabilityBalanced: String { localized(english: "Balanced", korean: "기본", japanese: "標準", chineseSimplified: "均衡") }
    static var captionStabilitySteady: String { localized(english: "Steady", korean: "안정", japanese: "安定", chineseSimplified: "稳定") }
    static var captionAlignment: String { localized(english: "Caption Alignment", korean: "자막 정렬", japanese: "字幕の配置", chineseSimplified: "字幕对齐") }
    static var captionAlignmentDescription: String {
        localized(
            english: "Left alignment keeps the start of each line fixed while words stream in, so lines do not slide sideways.",
            korean: "왼쪽 정렬은 단어가 추가될 때 줄의 시작점이 고정되어 자막이 좌우로 밀리지 않습니다.",
            japanese: "左揃えでは単語が追加されても行の開始位置が固定され、字幕が左右にずれません。",
            chineseSimplified: "左对齐时，逐词出现的字幕行起点保持固定，不会左右滑动。"
        )
    }
    static var captionAlignmentCenter: String { localized(english: "Center", korean: "가운데", japanese: "中央", chineseSimplified: "居中") }
    static var captionAlignmentLeading: String { localized(english: "Left", korean: "왼쪽", japanese: "左", chineseSimplified: "左") }
    static var noFloatingCaptionsYet: String {
        localized(
            english: "Live captions will appear here.",
            korean: "실시간 자막이 여기에 표시됩니다.",
            japanese: "リアルタイム字幕がここに表示されます。", chineseSimplified: "实时字幕将在这里显示。"
        )
    }
    static var transcriptLint: String { localized(english: "Transcript Word Lint", korean: "기록 단어 다듬기", japanese: "記録単語の補正", chineseSimplified: "记录词语修正") }
    static var transcriptPolish: String { localized(english: "Transcript Polish", korean: "기록 다듬기", japanese: "記録を整える", chineseSimplified: "整理记录") }
    static var transcriptLintDescription: String {
        localized(
            english: "During silence, conservatively fixes transcription words when macOS spelling suggestions are confident. It does not remove repeated sentences or transcript content.",
            korean: "침묵 시간에 macOS 맞춤법 후보가 확실한 기록 단어만 보수적으로 고칩니다. 반복 문장이나 기록 내용은 제거하지 않습니다.",
            japanese: "無音時に、macOS の候補の確信度が高い場合だけ語句を修正します。繰り返しや文字起こしの内容は削除しません。", chineseSimplified: "在停顿时，利用 macOS 拼写建议谨慎修正识别词语，不删除重复句子或转写内容。"
        )
    }
    static var paragraphBreakSilenceInterval: String {
        localized(
            english: "Paragraph Break Silence",
            korean: "문단 개행 숨고르기",
            japanese: "段落を区切る無音時間", chineseSimplified: "分段停顿时长"
        )
    }
    static var paragraphBreakSilenceDescription: String {
        localized(
            english: "When speech resumes after this much silence, the transcript starts a new paragraph.",
            korean: "이 시간만큼 말이 멈춘 뒤 다시 시작되면 기록을 새 문단으로 나눕니다.",
            japanese: "指定した無音時間の後に発話が再開すると、文字起こしを新しい段落に分けます。", chineseSimplified: "停顿达到此时长后，再次说话时将另起一段。"
        )
    }
    static var sessionLength: String { localized(english: "Session Length", korean: "세션 길이", japanese: "セッション長", chineseSimplified: "会话时长") }
    static var sessionLengthStandard: String { localized(english: "Standard", korean: "일반", japanese: "標準", chineseSimplified: "标准") }
    static var sessionLengthThirtyMinutesOrMore: String { localized(english: "30+ minutes", korean: "30분 이상", japanese: "30分以上", chineseSimplified: "30 分钟以上") }
    static var sessionLengthStandardDescription: String {
        localized(
            english: "Keeps live updates as immediate as possible for short sessions.",
            korean: "짧은 세션에서 실시간 반응성을 최대한 유지합니다.",
            japanese: "短いセッションで字幕をできる限り早く更新します。", chineseSimplified: "短时间使用时，尽量即时更新字幕。"
        )
    }
    static var sessionLengthThirtyMinutesOrMoreDescription: String {
        localized(
            english: "Uses long-session safeguards: less frequent full-text UI updates, delayed translation bursts, and tail rendering for very long transcripts.",
            korean: "긴 세션 보호 모드를 사용합니다. 전체 텍스트 화면 갱신과 번역 폭주를 줄이고, 아주 긴 기록은 최근 부분만 렌더링합니다.",
            japanese: "長時間のセッションでは全文の更新頻度を抑え、翻訳をまとめて処理し、長い文字起こしは末尾を優先して表示します。", chineseSimplified: "长时间使用时，降低全文刷新频率、合并翻译请求，并仅显示超长文本的末尾内容。"
        )
    }
    static var savedTranscripts: String { localized(english: "Saved Transcripts", korean: "저장된 기록", japanese: "保存済み記録", chineseSimplified: "已保存记录") }
    static var savedMediaSubtitles: String {
        localized(english: "Media Subtitles", korean: "미디어 자막", japanese: "メディア字幕", chineseSimplified: "媒体字幕")
    }
    static var downloadSRT: String {
        localized(english: "Download SRT…", korean: "SRT 다운로드…", japanese: "SRT をダウンロード…", chineseSimplified: "下载 SRT…")
    }
    static var subtitleExportFailed: String {
        localized(
            english: "Caption export failed. Check the save location.",
            korean: "자막을 내보내지 못했습니다. 저장 위치를 확인하세요.",
            japanese: "字幕を書き出せませんでした。保存先を確認してください。",
            chineseSimplified: "字幕导出失败，请检查保存位置。"
        )
    }
    static var transcriptPersistence: String {
        localized(
            english: "Save Transcript Files",
            korean: "기록 파일 저장",
            japanese: "記録ファイルを保存",
            chineseSimplified: "保存记录文件"
        )
    }
    static var transcriptPersistenceDescription: String {
        localized(
            english: "When on, transcript text is saved as dated plain .txt files when capture stops or the app quits. When off, it stays in memory only.",
            korean: "켜면 캡처 중지 또는 앱 종료 시 기록을 날짜가 붙은 일반 .txt 파일로 저장합니다. 끄면 메모리에만 유지됩니다.",
            japanese: "オンにすると、キャプチャ停止時またはアプリ終了時に記録を日付付きのプレーンな .txt ファイルとして保存します。オフの場合はメモリ上だけに保持します。",
            chineseSimplified: "开启后，停止采集或退出应用时会将记录保存为带日期的纯文本 .txt 文件。关闭后仅保留在内存中。"
        )
    }
    static var savedTranscriptContent: String {
        localized(
            english: "Saved Content",
            korean: "저장 내용",
            japanese: "保存する内容", chineseSimplified: "保存内容"
        )
    }
    static var autoSave: String { localized(english: "Auto-save", korean: "자동 저장", japanese: "自動保存", chineseSimplified: "自动保存") }
    static var autoSaveDescription: String {
        localized(
            english: "Choose which transcript text to save when transcript file saving is enabled.",
            korean: "기록 파일 저장을 켰을 때 어떤 기록 텍스트를 저장할지 선택합니다.",
            japanese: "ファイルへの保存を有効にしたときに記録する内容を選びます。", chineseSimplified: "开启记录文件保存后，选择需要保存的文字内容。"
        )
    }
    static var openSaveFolder: String {
        localized(
            english: "Open Save Folder",
            korean: "저장 폴더 열기",
            japanese: "保存フォルダを開く", chineseSimplified: "打开保存文件夹"
        )
    }
    static var openLibrary: String {
        localized(
            english: "Open Library",
            korean: "저장소 열기",
            japanese: "ライブラリを開く", chineseSimplified: "打开记录库"
        )
    }
    static var manageSavedTranscripts: String {
        localized(
            english: "Manage Saved Transcripts",
            korean: "저장된 기록 관리",
            japanese: "保存済み記録を管理",
            chineseSimplified: "管理已保存记录"
        )
    }
    static var librarySummary: String {
        localized(
            english: "Review, edit, delete, or open saved transcript files in a focused library window.",
            korean: "저장된 기록 확인, 수정, 삭제, 폴더 열기는 별도 관리 창에서 처리합니다.",
            japanese: "ライブラリで保存済みの記録を確認、編集、削除できます。", chineseSimplified: "在独立窗口中查看、编辑、删除或打开已保存的记录文件。"
        )
    }
    static var savedEmpty: String {
        localized(
            english: "Saved transcript files will appear here when file saving is enabled.",
            korean: "기록 파일 저장을 켜면 저장된 기록이 여기에 표시됩니다.",
            japanese: "ファイル保存を有効にすると、保存済みの記録がここに表示されます。", chineseSimplified: "开启记录文件保存后，保存的字幕记录将在这里显示。"
        )
    }
    static var noSavedTranscriptSelected: String {
        localized(
            english: "Select a saved transcript.",
            korean: "저장된 기록을 선택하세요.",
            japanese: "保存済みの記録を選んでください。", chineseSimplified: "请选择一条已保存记录。"
        )
    }
    static var deleteAllSavedTranscripts: String {
        localized(
            english: "Delete All",
            korean: "모두 지우기",
            japanese: "すべて削除", chineseSimplified: "全部删除"
        )
    }
    static var deleteAllSavedTranscriptsConfirmation: String {
        localized(
            english: "Delete all saved TXT records? This cannot be undone.",
            korean: "저장된 TXT 기록을 모두 지울까요? 이 작업은 되돌릴 수 없습니다.",
            japanese: "保存済みの TXT 記録をすべて削除しますか？この操作は取り消せません。", chineseSimplified: "确定删除全部 TXT 记录吗？此操作无法撤销。"
        )
    }
    static var deleteAllSavedTranscriptsHelp: String {
        localized(
            english: "Delete every saved TXT record.",
            korean: "저장된 모든 TXT 기록을 삭제합니다.",
            japanese: "保存済みの TXT 記録をすべて削除します。", chineseSimplified: "删除全部已保存的 TXT 记录。"
        )
    }
    static var editSaved: String { localized(english: "Edit Saved", korean: "저장본 편집", japanese: "記録を編集", chineseSimplified: "编辑记录") }
    static var title: String { localized(english: "Title", korean: "제목", japanese: "タイトル", chineseSimplified: "标题") }
    static var original: String { localized(english: "Original", korean: "원문", japanese: "原文", chineseSimplified: "原文") }
    static var originalDescription: String {
        localized(
            english: "Incoming speech with live paragraph cleanup.",
            korean: "들어오는 음성을 실시간 문단 정리와 함께 보여줍니다.",
            japanese: "段落を整えながら表示する文字起こしです。", chineseSimplified: "实时显示识别原文，并整理段落。"
        )
    }
    static var transcriptText: String { localized(english: "Transcript Text", korean: "기록 텍스트", japanese: "文字起こし", chineseSimplified: "记录正文") }
    static var deleteSavedTranscript: String { localized(english: "Delete Transcript", korean: "기록 삭제", japanese: "記録を削除", chineseSimplified: "删除记录") }
    static var deleteSavedTranscriptConfirmation: String {
        localized(
            english: "Delete this saved transcript? This cannot be undone.",
            korean: "이 저장 기록을 삭제할까요? 이 작업은 되돌릴 수 없습니다.",
            japanese: "この保存済み文字起こしを削除しますか？この操作は取り消せません。",
            chineseSimplified: "要删除这份已保存的转写记录吗？此操作无法撤销。"
        )
    }
    static var translation: String { localized(english: "Translation", korean: "번역", japanese: "訳文", chineseSimplified: "译文") }
    static var translationDescription: String {
        localized(
            english: "Translated output aligned to the same transcript flow.",
            korean: "같은 기록 흐름에 맞춰 번역 결과를 정렬해 보여줍니다.",
            japanese: "原文に対応する訳文です。", chineseSimplified: "与原文对应的翻译内容。"
        )
    }
    static var saveEdits: String { localized(english: "Save Edits", korean: "수정 저장", japanese: "変更を保存", chineseSimplified: "保存修改") }
    static var liveCaptions: String { localized(english: "Live Captions", korean: "실시간 기록", japanese: "リアルタイム字幕", chineseSimplified: "实时字幕") }
    static var transcriptWorkspace: String { localized(english: "Transcript Workspace", korean: "실시간 기록", japanese: "文字起こし画面", chineseSimplified: "字幕工作区") }
    static var delete: String { localized(english: "Delete", korean: "삭제", japanese: "削除", chineseSimplified: "删除") }
    static var waitingForTranscript: String {
        localized(
            english: "Captions will appear here.",
            korean: "기록이 시작되면 여기에 표시됩니다.",
            japanese: "字幕がここに表示されます。", chineseSimplified: "字幕将在这里显示。"
        )
    }
    static var transcriptSavedToast: String {
        localized(
            english: "Transcript saved",
            korean: "기록이 저장되었습니다",
            japanese: "記録を保存しました", chineseSimplified: "记录已保存"
        )
    }
    static var copy: String { localized(english: "Copy", korean: "복사", japanese: "コピー", chineseSimplified: "复制") }
    static var copied: String { localized(english: "Copied", korean: "복사됨", japanese: "コピーしました", chineseSimplified: "已复制") }
    static var appleIntelligenceWritingTools: String {
        localized(
            english: "Apple Intelligence Writing Tools",
            korean: "Apple Intelligence 글쓰기 도구",
            japanese: "Apple Intelligence 作文ツール", chineseSimplified: "Apple Intelligence 写作工具"
        )
    }
    static var transcriptCleanupShort: String {
        localized(
            english: "Format with AI",
            korean: "AI로 본문 정리",
            japanese: "AI で本文を整形", chineseSimplified: "AI 整理正文"
        )
    }
    static var transcriptCleanupHelp: String {
        localized(
            english: "Use the selected AI to restore punctuation and paragraphs while preserving the language and content. Review the draft, then save edits.",
            korean: "현재 선택한 AI로 언어와 내용을 유지하면서 구두점과 문단을 정리합니다. 결과를 확인한 뒤 변경 사항을 저장하세요.",
            japanese: "現在の AI で言語と内容を保ったまま句読点と段落を整えます。下書きを確認してから変更を保存してください。", chineseSimplified: "使用当前选择的 AI 补标点、分段，并修正明显的转写错误。保留原语言和内容，检查后再保存。"
        )
    }
    static func transcriptCleanupRunning(_ model: String) -> String {
        localized(
            english: "Formatting transcript with \(model)…",
            korean: "\(model)로 본문 정리 중…",
            japanese: "\(model) で本文を整形中…", chineseSimplified: "正在使用 \(model) 整理正文…"
        )
    }
    static var transcriptCleanupComplete: String {
        localized(
            english: "Formatting complete. Review and save edits.",
            korean: "본문 정리가 완료되었습니다. 확인 후 변경 사항을 저장하세요.",
            japanese: "整形が完了しました。確認して変更を保存してください。", chineseSimplified: "AI 整理正文完成，请检查并保存修改。"
        )
    }
    static func transcriptCleanupFailed(_ model: String, reason: String) -> String {
        localized(
            english: "Formatting with \(model) failed: \(reason)",
            korean: "\(model) 본문 정리 실패: \(reason)",
            japanese: "\(model) による整形に失敗しました：\(reason)", chineseSimplified: "\(model) 整理正文失败：\(reason)"
        )
    }
    static func copyTranscriptPane(_ title: String) -> String {
        localized(english: "Copy \(title)", korean: "\(title) 복사", japanese: "\(title)をコピー", chineseSimplified: "复制\(title)")
    }
    static var listening: String { localized(english: "Listening", korean: "듣는 중", japanese: "聞き取り中", chineseSimplified: "正在监听") }
    static var idle: String { localized(english: "Idle", korean: "대기", japanese: "待機中", chineseSimplified: "空闲") }
    static var noCaptionsYet: String { localized(english: "No captions yet", korean: "아직 기록 없음", japanese: "字幕はまだありません", chineseSimplified: "暂无字幕") }
    static var noCaptionsDescription: String {
        localized(
            english: "Start capture, play audio on this Mac, and grant Screen Recording, System Audio Recording, and Speech permissions.",
            korean: "캡처를 시작하고 이 Mac에서 오디오를 재생한 뒤 화면 기록, 시스템 오디오 녹음, 음성 인식 권한을 허용하세요.",
            japanese: "収録を開始して Mac で音声を再生します。必要に応じて画面収録、システム音声の収録、音声認識を許可してください。", chineseSimplified: "开始监听后，在 Mac 上播放音频，并允许屏幕录制、系统音频录制和语音识别权限。"
        )
    }
    static var musicAppCaptureRequiresNewerMacOS: String {
        localized(
            english: "Listening to the Music app requires macOS 14.2 or later.",
            korean: "음악 앱을 들으려면 macOS 14.2 이상이 필요합니다.",
            japanese: "「ミュージック」アプリの音声を聞き取るには macOS 14.2 以降が必要です。",
            chineseSimplified: "监听「音乐」App 需要 macOS 14.2 或以上。"
        )
    }
    static var musicAppNoCaptionsDescription: String {
        guard PlatformSupport.supportsAudioTap else { return musicAppCaptureRequiresNewerMacOS }
        return localized(
            english: "Play audio in the Music app, then start listening. Allow System Audio Recording when macOS asks.",
            korean: "음악 앱에서 오디오를 재생한 뒤 듣기를 시작하세요. macOS가 요청하면 시스템 오디오 녹음을 허용하세요.",
            japanese: "「ミュージック」アプリで音声を再生してから聞き取りを開始してください。macOS に求められたらシステム音声の収録を許可してください。",
            chineseSimplified: "在「音乐」App 中播放音频，再开始监听。macOS 提示时，请允许系统音频录制。"
        )
    }
    static func gptTranscriptionNoCaptionsDescription(for source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(
                english: "Start capture, play audio on this Mac, and grant Screen Recording and System Audio Recording permissions.",
                korean: "캡처를 시작하고 이 Mac에서 오디오를 재생한 뒤 화면 기록과 시스템 오디오 녹음 권한을 허용하세요.",
                japanese: "キャプチャを開始してMacで音声を再生し、画面収録とシステムオーディオ収録を許可してください。",
                chineseSimplified: "开始捕获并在这台 Mac 上播放音频，然后允许屏幕录制和系统音频录制。"
            )
        case .microphone:
            localized(
                english: "Start capture and grant Microphone access when macOS asks.",
                korean: "캡처를 시작하고 macOS가 요청하면 마이크 접근을 허용하세요.",
                japanese: "キャプチャを開始し、macOSから求められたらマイクへのアクセスを許可してください。",
                chineseSimplified: "开始捕获，并在 macOS 提示时允许麦克风访问。"
            )
        case .musicApp:
            musicAppNoCaptionsDescription
        }
    }
    static var openPrivacySettings: String {
        localized(
            english: "Open Privacy Settings",
            korean: "개인정보 보호 설정 열기",
            japanese: "プライバシー設定を開く", chineseSimplified: "打开隐私设置"
        )
    }
    static var openAPIKeySettings: String {
        localized(
            english: "Open API Key Settings",
            korean: "API 키 설정 열기",
            japanese: "APIキー設定を開く",
            chineseSimplified: "打开 API 密钥 设置"
        )
    }
    static var retry: String {
        localized(
            english: "Retry",
            korean: "다시 시도",
            japanese: "再試行",
            chineseSimplified: "重试"
        )
    }
    static var dismiss: String {
        localized(
            english: "Dismiss",
            korean: "닫기",
            japanese: "閉じる",
            chineseSimplified: "关闭"
        )
    }
    static var dismissStartFailure: String {
        localized(
            english: "Dismiss start failure",
            korean: "시작 실패 안내 닫기",
            japanese: "開始失敗の案内を閉じる",
            chineseSimplified: "关闭启动失败提示"
        )
    }
    static var permissions: String { localized(english: "Permissions", korean: "권한", japanese: "権限", chineseSimplified: "权限") }
    static var permissionsHelp: String {
        localized(
            english: "Wenyi needs Screen Recording, System Audio Recording, and Speech Recognition permission. After changing privacy settings, quit and relaunch the app.",
            korean: "Wenyi에는 화면 기록, 시스템 오디오 녹음, 음성 인식 권한이 필요합니다. 개인정보 보호 설정을 변경한 뒤 앱을 종료하고 다시 실행하세요.",
            japanese: "聞訳には画面収録、システム音声の収録、音声認識の許可が必要です。設定を変更したらアプリを開き直してください。", chineseSimplified: "闻译需要屏幕录制、系统音频录制和语音识别权限。更改隐私设置后，请退出并重新打开应用。"
        )
    }
    static var checkingScreenPermission: String {
        localized(
            english: "Checking screen recording permission...",
            korean: "화면 기록 권한 확인 중...",
            japanese: "画面収録の権限を確認中…", chineseSimplified: "正在检查屏幕录制权限…"
        )
    }
    static var checkingMicrophonePermission: String {
        localized(
            english: "Checking microphone permission...",
            korean: "마이크 권한 확인 중...",
            japanese: "マイクの権限を確認中…", chineseSimplified: "正在检查麦克风权限…"
        )
    }
    static var checkingSpeechPermission: String {
        localized(
            english: "Checking speech recognition permission...",
            korean: "음성 인식 권한 확인 중...",
            japanese: "音声認識の権限を確認中…", chineseSimplified: "正在检查语音识别权限…"
        )
    }
    static var connectingGeminiLiveTranslation: String {
        localized(
            english: "Connecting to Gemini Live Translate...",
            korean: "Gemini 실시간 번역에 연결 중...",
            japanese: "Gemini Live Translate に接続中…", chineseSimplified: "正在连接 Gemini Live Translate…"
        )
    }
    static var connectingMetaScribe: String {
        localized(
            english: "Connecting to Meta Scribe...",
            korean: "Meta 스크라이브에 연결 중...",
            japanese: "Meta Scribeに接続中...",
            chineseSimplified: "正在连接 Meta Scribe..."
        )
    }
    static var connectingGPTTranscription: String {
        localized(
            english: "Connecting to OpenAI transcription...",
            korean: "OpenAI 원문 전사에 연결 중...",
            japanese: "OpenAI文字起こしに接続中...",
            chineseSimplified: "正在连接 OpenAI 转写..."
        )
    }
    static func startingCapture(for source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(english: "Starting Mac audio capture...", korean: "Mac 오디오 캡처 시작 중...", japanese: "Mac の音声収録を開始中…", chineseSimplified: "正在启动 Mac 音频采集…")
        case .microphone:
            localized(english: "Starting microphone capture...", korean: "마이크 캡처 시작 중...", japanese: "マイクの収録を開始中…", chineseSimplified: "正在启动麦克风采集…")
        case .musicApp:
            localized(english: "Starting Music app audio capture...", korean: "음악 앱 오디오 캡처 시작 중...", japanese: "「ミュージック」アプリの音声収録を開始中…", chineseSimplified: "正在启动「音乐」App 音频采集…")
        }
    }
    static func listeningForSpeech(from source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(english: "Listening to Mac audio, waiting for speech...", korean: "Mac 오디오를 듣는 중, 음성을 기다리는 중...", japanese: "Mac の音声から発話を検出中…", chineseSimplified: "正在监听 Mac 音频，等待语音…")
        case .microphone:
            localized(english: "Listening to microphone, waiting for speech...", korean: "마이크를 듣는 중, 음성을 기다리는 중...", japanese: "マイク入力から発話を検出中…", chineseSimplified: "正在监听麦克风，等待语音…")
        case .musicApp:
            localized(english: "Listening to the Music app, waiting for speech...", korean: "음악 앱을 듣는 중, 음성을 기다리는 중...", japanese: "「ミュージック」アプリの音声から発話を検出中…", chineseSimplified: "正在监听「音乐」App，等待语音…")
        }
    }
    static var translating: String { localized(english: "Translating...", korean: "번역 중...", japanese: "翻訳中…", chineseSimplified: "正在翻译…") }
    static var translationDisabledForSpeechOnly: String {
        localized(
            english: "Translation is off in Transcribe Only mode.",
            korean: "전사만 모드에서는 번역이 꺼져 있습니다.",
            japanese: "文字起こしのみのモードでは翻訳を行いません。", chineseSimplified: "仅转写模式不进行翻译。"
        )
    }
    static var sameLanguageTranslationUnavailable: String {
        localized(
            english: "Choose different source and target languages to translate.",
            korean: "번역하려면 원문과 번역 언어를 다르게 선택하세요.",
            japanese: "翻訳するには原文と訳文に別の言語を選んでください。", chineseSimplified: "请为翻译选择不同的源语言和目标语言。"
        )
    }
    static var untitledTranscript: String { localized(english: "Untitled Transcript", korean: "제목 없는 기록", japanese: "名称未設定の記録", chineseSimplified: "未命名记录") }

    static func languageSummary(source: String, target: String) -> String {
        localized(english: "\(source) to \(target)", korean: "\(source) → \(target)", japanese: "\(source) → \(target)", chineseSimplified: "\(source) → \(target)")
    }

    static func transcribeLanguageSummary(source: String) -> String {
        localized(
            english: "Transcribe \(source)",
            korean: "\(source) 전사",
            japanese: "\(source) の文字起こし",
            chineseSimplified: "转写\(source)"
        )
    }

    static func openAILanguageSummary(target: String) -> String {
        localized(
            english: "Auto-detect to \(target)",
            korean: "자동 감지 → \(target)",
            japanese: "自動検出 → \(target)",
            chineseSimplified: "自动检测 → \(target)"
        )
    }

    static func autoDetectionLanguageChangePaused(current: String, detected: String) -> String {
        localized(
            english: "\(detected) detected after \(current). Waiting for confirmation.",
            korean: "\(current) 다음에 \(detected)이 감지되었습니다. 확인을 기다리는 중입니다.",
            japanese: "\(current)の後に\(detected)を検出しました。確認待ちです。",
            chineseSimplified: "在\(current)之后检测到\(detected)。正在等待确认。"
        )
    }

    static func autoDetectionLanguageChangeMessage(current: String, detected: String, target: String) -> String {
        localized(
            english: "Wenyi was translating \(current) to \(target), then detected \(detected) after a pause. Start a new session to avoid mixing languages in the same transcript.",
            korean: "Wenyi가 \(current)에서 \(target)으로 번역하던 중, 잠시 멈춘 뒤 \(detected)이 감지되었습니다. 같은 기록에 언어가 섞이지 않도록 새 세션으로 시작하세요.",
            japanese: "聞訳は\(current)から\(target)へ翻訳中でしたが、一時停止後に\(detected)を検出しました。同じ記録で言語が混ざらないよう、新しいセッションを開始してください。",
            chineseSimplified: "闻译 原本正在将\(current)翻译为\(target)，暂停后检测到\(detected)。请开始新会话，避免同一记录中混合语言。"
        )
    }

    static func lineCount(_ count: Int) -> String {
        localized(english: "\(count) lines", korean: "\(count)줄", japanese: "\(count) 行", chineseSimplified: "\(count) 行")
    }

    static func seconds(_ seconds: Double) -> String {
        let value = seconds.rounded(.toNearestOrAwayFromZero) == seconds
            ? String(Int(seconds))
            : String(format: "%.1f", seconds)
        return localized(english: "\(value) sec", korean: "\(value)초", japanese: "\(value) 秒", chineseSimplified: "\(value) 秒")
    }

    static func speechModelAvailabilityDetail(source: String, status: String) -> String {
        localized(
            english: "Source: \(source). Local asset: \(status).",
            korean: "원문: \(source). 로컬 자산: \(status).",
            japanese: "原文：\(source)。ローカルリソース：\(status)。", chineseSimplified: "源语言：\(source)。本地资源：\(status)。"
        )
    }

    static func translationModelAvailabilityDetail(source: String, target: String, status: String) -> String {
        localized(
            english: "\(source) to \(target). Local asset: \(status).",
            korean: "\(source) → \(target). 로컬 자산: \(status).",
            japanese: "\(source) → \(target)。ローカルリソース：\(status)。", chineseSimplified: "\(source) → \(target)。本地资源：\(status)。"
        )
    }

    static func combinedModelAvailabilityDetail(
        model: String,
        speechStatus: String,
        translationStatus: String
    ) -> String {
        localized(
            english: "Speech: \(speechStatus). Translation: \(translationStatus).",
            korean: "음성 인식: \(speechStatus). 번역: \(translationStatus).",
            japanese: "音声認識：\(speechStatus)。翻訳：\(translationStatus)。", chineseSimplified: "语音识别：\(speechStatus)。翻译：\(translationStatus)。"
        )
    }

    static func openAIModelAvailabilityDetail(hasAPIKey: Bool) -> String {
        localized(
            english: hasAPIKey ? "OpenAI API key is saved in Keychain." : "Save an OpenAI API key in Settings.",
            korean: hasAPIKey ? "OpenAI API 키가 Keychain에 저장되어 있습니다." : "설정에서 OpenAI API 키를 저장하세요."
        )
    }

    static func openAITranslationInstructions(source: String, target: String) -> String {
        localized(
            english: "Translate from \(source) to \(target). Return only the translated text. Preserve paragraph breaks and line breaks.",
            korean: "\(source)에서 \(target)로 번역하세요. 번역문만 반환하고 문단과 줄바꿈은 유지하세요.",
            japanese: "\(source)から\(target)に翻訳してください。訳文のみを出力し、段落と改行を保ってください。",
            chineseSimplified: "Translate from \(source) to \(target). Return only the translated text. Preserve paragraph breaks and line breaks."
        )
    }

    static func openAIAPIKeychainFailed(_ status: OSStatus) -> String {
        localized(
            english: "Keychain operation failed: \(status).",
            korean: "Keychain 작업 실패: \(status).",
            japanese: "キーチェーンの操作に失敗しました：\(status)。", chineseSimplified: "钥匙串操作失败：\(status)。"
        )
    }

    static func geminiAPIKeychainFailed(_ status: OSStatus) -> String {
        localized(
            english: "Keychain operation failed: \(status).",
            korean: "Keychain 작업 실패: \(status).",
            japanese: "キーチェーンの操作に失敗しました：\(status)。", chineseSimplified: "钥匙串操作失败：\(status)。"
        )
    }

    static func metaAPIKeychainFailed(_ status: OSStatus) -> String {
        localized(
            english: "Keychain operation failed: \(status).",
            korean: "Keychain 작업 실패: \(status).",
            japanese: "Keychain操作に失敗しました: \(status)。",
            chineseSimplified: "钥匙串 操作失败：\(status)。"
        )
    }

    static var openAIInvalidResponse: String {
        localized(
            english: "OpenAI returned an invalid response.",
            korean: "OpenAI가 올바르지 않은 응답을 반환했습니다.",
            japanese: "OpenAI から無効な応答が返されました。", chineseSimplified: "OpenAI 返回了无效响应。"
        )
    }
    static var openAIRealtimeConnectionFailed: String {
        localized(
            english: "OpenAI Realtime connection failed. Check your network and API key, then try again.",
            korean: "OpenAI Realtime 연결에 실패했습니다. 네트워크와 API 키를 확인한 뒤 다시 시도하세요.",
            japanese: "OpenAI Realtimeへの接続に失敗しました。ネットワークとAPIキーを確認して、もう一度お試しください。",
            chineseSimplified: "OpenAI Realtime 连接失败。请检查网络和 API 密钥 后重试。"
        )
    }
    static var openAIEmptyOutput: String {
        localized(
            english: "OpenAI returned no translated text.",
            korean: "OpenAI가 번역 텍스트를 반환하지 않았습니다.",
            japanese: "OpenAI から訳文が返されませんでした。", chineseSimplified: "OpenAI 未返回译文。"
        )
    }

    static func openAIRequestFailed(statusCode: Int, message: String?) -> String {
        let detail = message.map { ": \($0)" } ?? ""
        return localized(
            english: "OpenAI request failed (\(statusCode))\(detail)",
            korean: "OpenAI 요청 실패(\(statusCode))\(detail)",
            japanese: "OpenAI へのリクエストが失敗しました（\(statusCode)）\(detail)", chineseSimplified: "OpenAI 请求失败（\(statusCode)）\(detail)"
        )
    }

    static var geminiInvalidResponse: String {
        localized(
            english: "Gemini returned an invalid response.",
            korean: "Gemini가 올바르지 않은 응답을 반환했습니다.",
            japanese: "Gemini から無効な応答が返されました。", chineseSimplified: "Gemini 返回了无效响应。"
        )
    }
    static var geminiConnectionFailed: String {
        localized(
            english: "Gemini Live connection failed. Check your network and API key, then try again.",
            korean: "Gemini Live 연결에 실패했습니다. 네트워크와 API 키를 확인한 뒤 다시 시도하세요.",
            japanese: "Gemini Live に接続できませんでした。ネット接続と API キーを確認して、再度お試しください。", chineseSimplified: "Gemini Live 连接失败，请检查网络和 API 密钥后重试。"
        )
    }
    static var metaInvalidResponse: String {
        localized(
            english: "Meta Scribe returned an invalid response.",
            korean: "Meta 스크라이브가 올바르지 않은 응답을 반환했습니다.",
            japanese: "Meta Scribeから無効な応答が返されました。",
            chineseSimplified: "Meta Scribe 返回了无效响应。"
        )
    }
    static var metaConnectionFailed: String {
        localized(
            english: "Meta Scribe connection failed. Check your network and API key, then try again.",
            korean: "Meta 스크라이브 연결에 실패했습니다. 네트워크와 API 키를 확인한 뒤 다시 시도하세요.",
            japanese: "Meta Scribeへの接続に失敗しました。ネットワークとAPIキーを確認してください。",
            chineseSimplified: "Meta Scribe 连接失败。请检查网络和 API 密钥 后重试。"
        )
    }
    static var metaRateLimited: String {
        localized(
            english: "Meta Scribe is rate limited. Wait a moment, then try again.",
            korean: "Meta 스크라이브 요청 한도에 도달했습니다. 잠시 후 다시 시도하세요.",
            japanese: "Meta Scribeの利用制限に達しました。しばらくしてから再試行してください。",
            chineseSimplified: "Meta Scribe 已达到速率限制。请稍后重试。"
        )
    }
    static var metaInvalidRequest: String {
        localized(
            english: "Meta Scribe rejected the session configuration.",
            korean: "Meta 스크라이브가 세션 구성을 거부했습니다.",
            japanese: "Meta Scribeがセッション設定を拒否しました。",
            chineseSimplified: "Meta Scribe 拒绝了会话配置。"
        )
    }

    static var translationCancelled: String {
        localized(
            english: "Translation cancelled.",
            korean: "번역이 취소되었습니다.",
            japanese: "翻訳をキャンセルしました。", chineseSimplified: "翻译已取消。"
        )
    }

    static func startFailed(_ message: String) -> String {
        localized(english: "Start failed: \(message)", korean: "시작 실패: \(message)", japanese: "開始できませんでした：\(message)", chineseSimplified: "启动失败：\(message)")
    }

    static func saveLibraryFailed(_ message: String) -> String {
        localized(
            english: "Could not save transcript library: \(message)",
            korean: "기록 저장소를 저장할 수 없습니다: \(message)",
            japanese: "記録ライブラリを保存できませんでした：\(message)", chineseSimplified: "无法保存记录库：\(message)"
        )
    }

    static func receivingAudioWaiting(sampleCount: Int, source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(
                english: "Receiving Mac audio (\(sampleCount) samples), waiting for speech...",
                korean: "Mac 오디오 수신 중(\(sampleCount) 샘플), 음성을 기다리는 중...",
                japanese: "Mac の音声を受信中（\(sampleCount) サンプル）。発話を待機しています…", chineseSimplified: "已接收 Mac 音频（\(sampleCount) 个采样），等待语音…"
            )
        case .microphone:
            localized(
                english: "Receiving microphone audio (\(sampleCount) samples), waiting for speech...",
                korean: "마이크 오디오 수신 중(\(sampleCount) 샘플), 음성을 기다리는 중...",
                japanese: "マイク音声を受信中（\(sampleCount) サンプル）。発話を待機しています…", chineseSimplified: "已接收麦克风音频（\(sampleCount) 个采样），等待语音…"
            )
        case .musicApp:
            listeningForSpeech(from: source)
        }
    }

    static func receivingSilentAudio(sampleCount: Int, level: Int, source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(
                english: "Receiving silent audio (\(sampleCount) samples, \(level) dB). Check System Audio Recording.",
                korean: "무음 오디오 수신 중(\(sampleCount) 샘플, \(level) dB). 시스템 오디오 녹음 권한을 확인하세요.",
                japanese: "無音を受信中（\(sampleCount) サンプル、\(level) dB）。システム音声の収録設定を確認してください。", chineseSimplified: "接收到静音音频（\(sampleCount) 个采样，\(level) dB），请检查系统音频录制权限。"
            )
        case .microphone:
            localized(
                english: "Receiving quiet microphone audio (\(sampleCount) samples, \(level) dB). Check Microphone permission or input level.",
                korean: "마이크 무음에 가까운 오디오 수신 중(\(sampleCount) 샘플, \(level) dB). 마이크 권한 또는 입력 레벨을 확인하세요.",
                japanese: "マイク入力が小さすぎます（\(sampleCount) サンプル、\(level) dB）。権限または入力レベルを確認してください。", chineseSimplified: "麦克风声音较小（\(sampleCount) 个采样，\(level) dB），请检查麦克风权限或输入音量。"
            )
        case .musicApp:
            localized(
                english: "Waiting for Music app audio. Check playback and System Audio Recording permission.",
                korean: "음악 앱 오디오를 기다리는 중입니다. 재생 상태와 시스템 오디오 녹음 권한을 확인하세요.",
                japanese: "「ミュージック」アプリの音声を待機中です。再生とシステム音声の収録権限を確認してください。",
                chineseSimplified: "正在等待「音乐」App 音频。请检查播放状态和系统音频录制权限。"
            )
        }
    }

    static func receivingAudioTranscribing(sampleCount: Int, level: Int, source: AudioInputSource) -> String {
        switch source {
        case .systemAudio:
            localized(
                english: "Receiving Mac audio (\(sampleCount) samples, \(level) dB), transcribing live...",
                korean: "Mac 오디오 수신 중(\(sampleCount) 샘플, \(level) dB), 실시간 기록 중...",
                japanese: "Mac の音声を受信して文字起こし中（\(sampleCount) サンプル、\(level) dB）…", chineseSimplified: "正在接收 Mac 音频（\(sampleCount) 个采样，\(level) dB）并实时识别…"
            )
        case .microphone:
            localized(
                english: "Receiving microphone audio (\(sampleCount) samples, \(level) dB), transcribing live...",
                korean: "마이크 오디오 수신 중(\(sampleCount) 샘플, \(level) dB), 실시간 기록 중...",
                japanese: "マイク音声を受信して文字起こし中（\(sampleCount) サンプル、\(level) dB）…", chineseSimplified: "正在接收麦克风音频（\(sampleCount) 个采样，\(level) dB）并实时识别…"
            )
        case .musicApp:
            localized(
                english: "Receiving Music app audio (\(sampleCount) samples, \(level) dB), transcribing live...",
                korean: "음악 앱 오디오 수신 중(\(sampleCount) 샘플, \(level) dB), 실시간 기록 중...",
                japanese: "「ミュージック」アプリの音声を受信して文字起こし中（\(sampleCount) サンプル、\(level) dB）…",
                chineseSimplified: "正在接收「音乐」App 音频（\(sampleCount) 个采样，\(level) dB）并实时识别…"
            )
        }
    }

    static func unsupportedTranslation(source: String, target: String) -> String {
        localized(
            english: "Apple Translation does not support \(source) to \(target).",
            korean: "Apple Translation은 \(source) → \(target) 번역을 지원하지 않습니다.",
            japanese: "Apple 翻訳は \(source) → \(target) に対応していません。", chineseSimplified: "Apple 翻译不支持从\(source)翻译为\(target)。"
        )
    }

    static var speechPermissionDenied: String {
        localized(
            english: "Speech recognition permission was not granted.",
            korean: "음성 인식 권한이 허용되지 않았습니다.",
            japanese: "音声認識が許可されていません。", chineseSimplified: "未获得语音识别权限。"
        )
    }
    static var recognizerUnavailable: String {
        localized(
            english: "The selected speech recognizer is unavailable.",
            korean: "선택한 음성 인식기를 사용할 수 없습니다.",
            japanese: "選択した音声認識エンジンを利用できません。", chineseSimplified: "所选语音识别引擎不可用。"
        )
    }
    static var screenRecordingNotGranted: String {
        localized(
            english: "macOS does not recognize Screen Recording access for this Wenyi build. If it is already enabled, keep only the current app, toggle access once, then quit and relaunch Wenyi.",
            korean: "macOS가 현재 Wenyi 빌드의 화면 기록 권한을 인식하지 못합니다. 이미 허용했다면 현재 앱만 남기고 권한을 한 번 껐다 켠 뒤 Wenyi를 종료하고 다시 실행하세요.",
            japanese: "macOS がこのビルドの画面収録権限を認識していません。すでに許可している場合は現在のアプリだけを残し、権限を切り替えてから聞訳を開き直してください。", chineseSimplified: "macOS 未认可此版本闻译的屏幕录制权限。如已开启，请仅保留当前应用，重新关闭并开启权限，然后退出并重新打开闻译。"
        )
    }
    static var microphoneNotGranted: String {
        localized(
            english: "macOS does not recognize Microphone access for this Wenyi build. If it is already enabled, keep only the current app, toggle access once, then quit and relaunch Wenyi.",
            korean: "macOS가 현재 Wenyi 빌드의 마이크 권한을 인식하지 못합니다. 이미 허용했다면 현재 앱만 남기고 권한을 한 번 껐다 켠 뒤 Wenyi를 종료하고 다시 실행하세요.",
            japanese: "macOS がこのビルドのマイク権限を認識していません。すでに許可している場合は現在のアプリだけを残し、権限を切り替えてから聞訳を開き直してください。", chineseSimplified: "macOS 未认可此版本闻译的麦克风权限。如已开启，请仅保留当前应用，重新关闭并开启权限，然后退出并重新打开闻译。"
        )
    }
    static var microphoneUnavailable: String {
        localized(
            english: "The microphone input could not be started.",
            korean: "마이크 입력을 시작할 수 없습니다.",
            japanese: "マイク入力を開始できませんでした。", chineseSimplified: "无法启动麦克风输入。"
        )
    }
    static var noActiveDisplay: String {
        localized(
            english: "No active display was available for system audio capture.",
            korean: "시스템 오디오 캡처에 사용할 수 있는 활성 디스플레이가 없습니다.",
            japanese: "システム音声の収録に必要なディスプレイが見つかりませんでした。", chineseSimplified: "未找到可用于采集系统音频的活动显示器。"
        )
    }

    static func languageTitle(for id: String, fallback: String) -> String {
        switch id {
        case "en-US":
            localized(english: "English", korean: "영어", japanese: "英語", chineseSimplified: "英语")
        case "ko-KR":
            localized(english: "Korean", korean: "한국어", japanese: "韓国語", chineseSimplified: "韩语")
        case "ja-JP":
            localized(english: "Japanese", korean: "일본어", japanese: "日本語", chineseSimplified: "日语")
        case "zh-CN":
            localized(english: "Chinese Simplified", korean: "중국어 간체", japanese: "簡体字中国語", chineseSimplified: "简体中文")
        case "es-ES":
            localized(english: "Spanish", korean: "스페인어", japanese: "スペイン語", chineseSimplified: "西班牙语")
        case "fr-FR":
            localized(english: "French", korean: "프랑스어", japanese: "フランス語", chineseSimplified: "法语")
        case "de-DE":
            localized(english: "German", korean: "독일어", japanese: "ドイツ語", chineseSimplified: "德语")
        default:
            fallback
        }
    }
}
