// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get photoDayPartial => 'Android 只授权了部分照片。';

  @override
  String get photoDayDenied => '需要先在 Android 中允许读取照片，才能汇总相册。';

  @override
  String get photoDayUnavailable => '暂时无法读取本机相册。';

  @override
  String get photoDayUnclear => '这些照片的画面内容还无法可靠辨认。';

  @override
  String photoDaySummary(String date, int total, int analyzed) {
    return '可访问的相册中有 $total 张照片的拍摄日期是 $date。已在手机上分析 $analyzed 张。';
  }

  @override
  String photoDayLabel(String label, int count) {
    return '$label（$count 张）';
  }

  @override
  String photoDaySubjects(String subjects) {
    return '画面中识别到$subjects。';
  }

  @override
  String get lookupTopic => '你想查哪一项？';

  @override
  String get lookupOffline => '手机现在离线，没能搜索。';

  @override
  String get lookupNoApps => '在手机桌面可见的应用中没有查到匹配项。';

  @override
  String get lookupNoPages => '搜索没有找到结果。';

  @override
  String get lookupWebFailed => '搜索服务暂时没有返回可用结果。';

  @override
  String get lookupAppsFailed => '暂时无法读取手机的应用信息。';

  @override
  String get lookupReadOnly => '暂不支持这项操作。目前可以查询，也可以在你确认后导出当前对话。';

  @override
  String get agentClarify => '一次可以发三项查询。请写清楚每项操作，例如「搜索 Cubism；列出手机上安装了哪些应用」。';

  @override
  String get agentChecking => '正在识别请求';

  @override
  String get agentSearching => '正在搜索网页';

  @override
  String get agentReadingApps => '正在查看已安装的应用';

  @override
  String get agentReadingPhotos => '正在本机分析相册';

  @override
  String agentStep(String action, int step, int total) {
    return '$action · 第 $step 项，共 $total 项';
  }

  @override
  String agentAppMatches(int count) {
    return '在本机查到 $count 个匹配的应用';
  }

  @override
  String get agentWebMatches => '搜索结果';

  @override
  String get chatLinkFailed => '暂时无法打开这个链接。';

  @override
  String get agentSearchWeb => '搜索网页';

  @override
  String get agentInstalledApps => '已安装的应用';

  @override
  String get agentYesterdayPhotos => '昨天的照片';

  @override
  String agentSearchPrompt(String query) {
    return '搜索 $query';
  }

  @override
  String get agentAppsPrompt => '列出手机上安装了哪些应用';

  @override
  String get agentPhotosPrompt => '我昨天都拍了什么照片？';

  @override
  String get agentSearchTopic => '搜索内容';

  @override
  String get agentExportConversation => '导出对话';

  @override
  String get agentExportPrompt => '导出当前对话';

  @override
  String get agentExportConfirmation => '将当前对话中的消息保存为纯文本文件，并由你选择保存位置？';

  @override
  String get agentExportChooseLocation => '选择保存位置';

  @override
  String get agentExportEmpty => '当前没有可导出的已保存消息。';

  @override
  String get agentExportSaved => '已导出对话。';

  @override
  String get agentExportFailed => '未能保存对话。';

  @override
  String get agentExportYou => '你';

  @override
  String get connectDesktopRuntime => '查找这台电脑上的模型';

  @override
  String get voiceInterruptions => '允许语音打断';

  @override
  String get voiceInterruptionsHint => '在下次通话生效。设备启用回声消除后，可以开口插话。点按角色会继续当前播放。';

  @override
  String get liveWallpaper => '设为动态壁纸';

  @override
  String get avatarStage => '进入角色舞台';

  @override
  String get handTouchOne => '击掌！等等，这次我们踩着拍子来。';

  @override
  String get handTouchTwo => '手给你。下一小节，你来带拍？';

  @override
  String get legTouchOne => '被你发现我在偷偷数步子。刚才是三，还是四？';

  @override
  String get legTouchTwo => '左、并、右……这一遍换你领舞好不好？';

  @override
  String get footTouchOne => '嗒、嗒。光听脚尖的节奏，你猜得出是哪首歌吗？';

  @override
  String get footTouchTwo => '这双鞋今天还想多跳一支舞呢。';

  @override
  String get contactSettings => '角色什么时候联系我';

  @override
  String get morningContact => '早安。今天有没有哪件事，让你起床就有点期待？';

  @override
  String get eveningContact => '晚安。睡前要不要挑一件今天舍不得忘的小事，讲给我听？';

  @override
  String get meetingContact => '你刚才说要去开会，会开完了吗？';

  @override
  String get breakContact => '刚才休息得怎么样？想聊的时候，我在。';

  @override
  String get contactEnabled => '允许这个角色主动联系';

  @override
  String get contactTiming => '日常问候';

  @override
  String get contactMorning => '早安';

  @override
  String get contactNight => '晚安';

  @override
  String get contactBoth => '早晚各一次';

  @override
  String get contactQuiet => '夜间免打扰 · 22:00–08:00';

  @override
  String get contactCalls => '允许邀请我通话';

  @override
  String get contactPermission => '请在 Android 系统设置中允许 Talk2U 发送通知，以便接收角色邀请。';

  @override
  String get contactBackground => '退出 Talk2U 后也能收到消息。Android 可能延后投递。';

  @override
  String contactNext(String time) {
    return '下次计划联系时间 $time';
  }

  @override
  String get contactOpenNotifications => '打开通知设置';

  @override
  String get contactExactAlarms => '允许更准时地联系';

  @override
  String get morningContactNote => '早呀，给你留句早安。等你慢慢醒。';

  @override
  String get morningContactWarm => '醒了的话，就收下我这句早安吧。';

  @override
  String get eveningContactNote => '来跟你道声晚安。今天剩下的事，明天再慢慢来。';

  @override
  String get eveningContactWarm => '我冒个泡说声晚安。想说话的话，我在。';

  @override
  String get appTitle => 'Talk2U';

  @override
  String get companionArrival => '嗨，看到你啦。';

  @override
  String get companionRest => '刚才听你说累，我就想陪你坐一会儿。咱们可以安静一会儿。';

  @override
  String get companionRestQuiet => '你说累了，我记着呢。今天咱们就慢一点。';

  @override
  String get companionCelebrateQuiet => '刚又想起你说做到了。挺替你高兴的，这句话想单独跟你说。';

  @override
  String get companionCelebrate => '想到你说终于做到了，我也跟着乐了一下。谢谢你把这个好消息分给我。';

  @override
  String get companionAskMusic => '我有个小毛病，喜欢的歌总忍不住哼第二遍。你最近单曲循环的是哪首呀？';

  @override
  String get companionAskQuiet => '你来啦。今天有没有一件小事，想慢慢讲给我听？';

  @override
  String get companionAskDay => '要是让你给今天起个名字，你会叫它什么呀？';

  @override
  String get companionAskSmile => '看得我也有点想笑了。有什么好玩的，分我一点呀？';

  @override
  String companionAskSong(String song) {
    return '刚才那首《$song》，你最喜欢哪一段呀？';
  }

  @override
  String get companionSmile => '看到你笑，我也想笑了。';

  @override
  String get companionCloser => '咦，凑过来啦？';

  @override
  String get companionDim => '镜头里的光有点暗了。';

  @override
  String companionSongTitle(String title) {
    return '♪ $title';
  }

  @override
  String get companionSongbook => '歌单';

  @override
  String get companionChatOptions => '聊天选项';

  @override
  String companionSongMissing(String title) {
    return '歌单里还没有《$title》。可以导入这首歌的录音，也可以去音乐应用找。';
  }

  @override
  String get recordingImport => '导入歌曲录音';

  @override
  String get recordingImportFailed =>
      '歌曲导入失败。请选择可播放、时长不超过 20 分钟且大小不超过 128 MiB 的音频。';

  @override
  String get recordingSearch => '歌名或歌手';

  @override
  String get recordingFindSong => '按歌名或歌手点播';

  @override
  String get recordingFinding => '正在找歌…';

  @override
  String get recordingNetworkError => '暂时连不上音乐目录，仍可播放已导入的录音。';

  @override
  String recordingPreview(String track) {
    return '$track · iTunes Store 试听';
  }

  @override
  String get recordingOpenTrack => '在 Apple Music 收听 ↗';

  @override
  String get recordingOpenOriginal => '打开原曲页面 ↗';

  @override
  String recordingOpenedOriginal(String title) {
    return '已打开《$title》的官方曲目页。';
  }

  @override
  String get companionPlaybackStopped => '已停止播放。';

  @override
  String get recordingPreviewFailed => '找到曲目了，但这次没有可播放的完整录音。';

  @override
  String get recordingOpenMusic => '去音乐应用找';

  @override
  String get recordingSearchFailed => '无法打开音乐应用或浏览器。';

  @override
  String get recordingMelodies => '简谱哼唱';

  @override
  String get recordingChoose => '打开“聊天选项 → 歌单”可以导入歌曲录音，也可以按歌名或歌手搜索。';

  @override
  String recordingChoices(String tracks) {
    return '你的歌单里有 $tracks。';
  }

  @override
  String companionSongChoices(String titles) {
    return '我会哼《$titles》等曲子。完整曲目在“聊天选项 → 歌单”里。';
  }

  @override
  String get companionSongAdd => '添加旋律';

  @override
  String get companionSongSave => '保存旋律';

  @override
  String companionSongRemove(String title) {
    return '删除《$title》？';
  }

  @override
  String get companionSongName => '歌名';

  @override
  String get companionSongNotes => '简谱';

  @override
  String get companionSongHelp =>
      '用空格分隔音符，1–7 表示音高，0 休止，- 延长一拍。音符后加 / 表示半拍，. 表示附点，\' 或 , 表示高或低八度。例如 1 2 3 1 | 1 2 3 1。最长 90 秒。';

  @override
  String get companionSongInvalid => '请检查歌名和简谱。歌名要与已有曲目不同，旋律最长 90 秒。';

  @override
  String get companionSongFull => '最多可以保存 64 首自定义旋律。';

  @override
  String get companionSongStorageError => '无法读写本机歌单。';

  @override
  String get companionDanceUnavailable => '请启用动画，并选择已加载舞蹈动作的角色。';

  @override
  String get touchListening => '嗯，我在听。';

  @override
  String get touchHair => '头发都被你揉乱啦。';

  @override
  String get touchHere => '在这儿呢。';

  @override
  String get touchHello => '嗯？找我呀？';

  @override
  String get touchGentle => '等等……那里不可以。';

  @override
  String get touchGentleRepeat => '说好了，手要规矩一点。';

  @override
  String get touchBlunt => '变、变态！别碰那里。';

  @override
  String get touchBluntRepeat => '真是的，手收回去啦。';

  @override
  String get touchStepBackGentle => '请退开一点，好吗？';

  @override
  String get touchStepBackBlunt => '变态！你离我远一点！';

  @override
  String get cameraObservationStart => '开启观察会话';

  @override
  String get userGenderPreference => '你的性别';

  @override
  String get ferHint => '在设置中下载 FER+，即可启用视线跟随与表情互动（35 MB）。';

  @override
  String get ferReady => '已安装 · 本地面部表情识别';

  @override
  String get ferDownload => '下载 FER+';

  @override
  String get ferDownloadFailed => '下载或校验失败，点击重试。';

  @override
  String get ferConcern => '想聊聊吗？我也可以安静陪你一会儿。';

  @override
  String get ferUnavailable => 'FER+ 未能启动，请检查模型和设备运行环境。';

  @override
  String get cameraObservationStop => '停止观察会话';

  @override
  String get cameraObservationDescription =>
      '前置相机提供人脸和光线线索。选择“观察＋聆听”会为本次会话开启麦克风。画面和音频均在本机处理，对话不写入聊天记录。离开聊天页或进入后台会关闭镜头和麦克风。';

  @override
  String get cameraObservationEnable => '仅观察';

  @override
  String get observationWithListening => '观察＋聆听';

  @override
  String get observationMute => '关闭麦克风，继续观察';

  @override
  String get observationListeningStatus => '观察＋聆听 · 麦克风已启用';

  @override
  String get observationReplyTimeout => '端侧回复超时。';

  @override
  String get observationCaptionStatus => '观察＋聆听 · 麦克风已启用，角色用字幕回应';

  @override
  String get cameraObservationStarting => '正在开启摄像头';

  @override
  String get cameraObservationSearching => '摄像头已开启 · 等待人脸';

  @override
  String get cameraObservationDetected => '检测到人脸 · 视线跟随中';

  @override
  String get cameraObservationDenied => '未获得摄像头权限，请在系统设置中允许后重试。';

  @override
  String get cameraObservationUnsupported => '这台设备暂时无法使用前置摄像头观察。';

  @override
  String get cameraObservationFailed => '摄像头暂不可用，请关闭其它占用摄像头的应用后重试。';

  @override
  String get cameraObservationRestart => '摄像头已关闭，点击可重新开启。';

  @override
  String get cameraObservationClose => '关闭';

  @override
  String pauseDownloadFailed(String error) {
    return '暂停下载失败：$error';
  }

  @override
  String get qwenCapabilitiesFailed => '无法检查 Qwen3 QAIRT/NPU 模型状态，请重试。';

  @override
  String get qwenImportFailed => '端侧模型导入失败，原有模型保持不变。';

  @override
  String get qwenImportCancelled => '端侧模型导入已取消，原有模型保持不变。';

  @override
  String get qwenLoadFailed => 'Qwen3 QAIRT/NPU 模型加载失败，请重试。';

  @override
  String get qwenGenerateFailed => '端侧 Qwen3 生成失败，请重试。';

  @override
  String get unknownError => '操作失败，请重试。';

  @override
  String get mossErrorRuntime => 'MOSS 所需的 Qualcomm QNN HTP 运行时不可用。';

  @override
  String get mossErrorInit => 'MOSS QNN 初始化失败，请重试或重新导入部署包。';

  @override
  String get mossErrorModelMissing => '尚未导入 MOSS QNN HTP v81 部署包。';

  @override
  String get mossErrorSynthesis => 'MOSS 语音合成失败，请重试。';

  @override
  String get mossErrorImport => 'MOSS 部署包导入失败，请检查文件与校验结果。';

  @override
  String get mossErrorImportBusy => '已有 MOSS 导入任务在进行中，请稍候。';

  @override
  String get mossCancelled => 'MOSS 操作已取消。';

  @override
  String get mossErrorDelete => '删除 MOSS 部署包失败，请重试。';

  @override
  String get senseVoiceErrorCheck => '无法检查 SenseVoice 识别模型，请重试。';

  @override
  String get senseVoiceErrorRecognition => 'SenseVoice 识别失败，请重试或重新安装模型。';

  @override
  String get senseVoiceErrorDownload => 'SenseVoice 模型下载中断，请重试；已保留断点。';

  @override
  String get senseVoiceErrorRecording => '麦克风录音失败，请检查权限与设备占用。';

  @override
  String get senseVoiceErrorImport => 'SenseVoice 模型导入失败，请检查 ZIP 文件。';

  @override
  String get senseVoiceCancelled => 'SenseVoice 操作已取消。';

  @override
  String get live2dDesktopHostMissing =>
      '桌面端 Live2D 宿主资源未安装：缺少 assets/live2d/index.html 与合法的 Cubism Core for Web。请按 README 的桌面渲染说明补齐后重新构建；Android 不受影响。';

  @override
  String get settings => '设置';

  @override
  String get appearance => '外观与语言';

  @override
  String get themeMode => '主题模式';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get colorScheme => '配色方案';

  @override
  String get colorTeal => '青绿';

  @override
  String get colorBlue => '蓝色';

  @override
  String get colorGreen => '绿色';

  @override
  String get colorRose => '玫红';

  @override
  String get language => '界面语言';

  @override
  String get languageSystem => '跟随系统语言';

  @override
  String get languageChinese => '中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get modelAndApi => '模型与接口';

  @override
  String get deviceAi => '设备端侧 AI';

  @override
  String get offlineRecognition => '端侧语音识别';

  @override
  String get mossSpeech => 'MOSS 端侧语音';

  @override
  String mossPackageMissing(String size) {
    return '未导入 · 部署包约 $size，需从模型来源获取';
  }

  @override
  String get mossRuntimeReady => 'MOSS QNN HTP 已初始化';

  @override
  String get mossChooseDirectory => '请选择包含 moss-qnn-deployment.json 的目录';

  @override
  String get mossChooseZip => '请选择 moss-qnn-v81-streaming.zip 文件';

  @override
  String get mossImporting => '正在导入模型';

  @override
  String get mossImportedInitialized => 'MOSS QNN HTP 模型已导入并初始化';

  @override
  String get startupPreparing => '正在准备本地对话...';

  @override
  String startupFailed(String error) {
    return '启动失败：$error';
  }

  @override
  String get rustCoreTimeout => 'Rust 核心加载超时';

  @override
  String get localDataTimeout => '本地数据初始化超时';

  @override
  String get retry => '重试';

  @override
  String get live2dDiagnostics => 'Live2D 性能';

  @override
  String get live2dDiagnosticsAutoRefresh => '每 1 秒自动刷新，无需关闭窗口';

  @override
  String get renderBackend => '实际后端';

  @override
  String get gpuDevice => 'GPU 设备';

  @override
  String get renderedFrames => '已渲染帧数';

  @override
  String get cpuUsage => 'CPU 使用率';

  @override
  String get gpuUsage => 'GPU 使用率';

  @override
  String get npuUsage => 'NPU 使用率';

  @override
  String get processScope => '应用进程';

  @override
  String get deviceScope => '整机';

  @override
  String get usageUnavailable => '不可用';

  @override
  String get gpuUsageUnavailable => '不可用：应用无权读取 GPU 利用率节点';

  @override
  String get npuUsageUnavailable => '不可用：Android/QNN 不向应用提供全局 NPU 利用率';

  @override
  String npuRecentWorkload(String value) {
    return '本应用最近 1 秒 HTP 调用占空比 $value%';
  }

  @override
  String get close => '关闭';

  @override
  String diagnosticsFailed(String error) {
    return '无法读取 Live2D 性能：$error';
  }

  @override
  String percentValue(String value) {
    return '$value%';
  }

  @override
  String get live2dDiagnosticsTooltip => 'Live2D 性能';

  @override
  String get reloadLive2d => '重新加载 Live2D';

  @override
  String get currentPlatformUnavailable => '当前平台没有可用的 Live2D 运行时';

  @override
  String get mossRuntimeUnavailable => 'QNN HTP 不可用';

  @override
  String get senseVoiceQnnUnsupported => 'QNN HTP · ASR / LID / SER / AED';

  @override
  String get platform => '平台';

  @override
  String get showSecret => '显示密钥';

  @override
  String get hideSecret => '隐藏密钥';

  @override
  String get apiKeyRequired => '请输入 API Key';

  @override
  String get apiUrl => '调用 URL';

  @override
  String get validHttpUrlRequired => '请输入完整的 HTTP(S) URL';

  @override
  String get chatModelId => '对话模型 ID';

  @override
  String get modelIdRequired => '请输入模型 ID';

  @override
  String get reasoningModelId => '推理模型 ID（可选）';

  @override
  String get maxOutputTokens => '最大输出 Token';

  @override
  String get tokenRangeError => '请输入 1 到 131072 之间的整数';

  @override
  String get enableReasoningByDefault => '默认启用推理管线';

  @override
  String get reasoningRequiresModel => '仅在当前平台配置了推理模型时生效';

  @override
  String get saveConfiguration => '保存配置';

  @override
  String get testConnection => '测试连接';

  @override
  String get manageModel => '管理端侧模型';

  @override
  String get deleteModel => '删除模型';

  @override
  String get installQwen => '安装端侧模型';

  @override
  String get qwenPresetHub => '可从 Qualcomm AI Hub 下载';

  @override
  String get qwenPresetImportOnly => '官方未发布部署包；请导入 QAIRT 或 Q4_0/Q8_0 的 GGUF';

  @override
  String get qwenPresetInstalled => '已安装';

  @override
  String get cancelDownload => '取消导入';

  @override
  String get importQwenBundle => '导入 QAIRT 部署包（NPU）';

  @override
  String get importQwenGguf => '导入 GGUF 模型';

  @override
  String get qwenAccelNpu => 'Qualcomm QNN HTP/NPU（已校验）';

  @override
  String get qwenAccelGpu => 'Adreno GPU · llama.cpp OpenCL（已校验）';

  @override
  String get qwenAccelCpu => 'CPU — 该模型包没有可用加速器';

  @override
  String get qwenAccelPending => '加速器已载入；首次完整回复后校验';

  @override
  String get qwenAccelNotLoaded => '模型已安装；加速器尚未载入';

  @override
  String get qwenImportedNotDetected => '模型已复制，但运行时未识别到它';

  @override
  String get qwenImportCancelledDetail => '导入已取消，原有模型保持不变。';

  @override
  String qwenImportFailedDetail(String raw) {
    return '$raw\n原有模型未被替换。';
  }

  @override
  String qwenGgufQuantizationUnsupported(String quantization) {
    return '此导入器支持 Q4_0 和 Q8_0。请选择其中一种量化格式的 GGUF。当前格式为 $quantization。';
  }

  @override
  String qwenInstallFirst(String model) {
    return '请先导入 $model 模型';
  }

  @override
  String get deleteSenseVoice => '删除 SenseVoice';

  @override
  String get downloadSenseVoice => '下载 SenseVoice';

  @override
  String get deleteMoss => '删除 MOSS-TTS-Nano';

  @override
  String get importMoss => '导入 MOSS QNN HTP 部署包';

  @override
  String get importMossZip => '从 ZIP 文件导入';

  @override
  String get importMossDir => '从解压目录导入';

  @override
  String get importSherpaZip => '从本地 ZIP 文件导入';

  @override
  String get downloadFromInternet => '从网络下载';

  @override
  String get mossVoice => 'MOSS 内置克隆音色';

  @override
  String get stopPreview => '停止试听';

  @override
  String get previewVoice => '试听当前音色';

  @override
  String get mossPreviewText => '你好，很高兴认识你。今天想聊些什么？我会认真听，也会自然地回应你。';

  @override
  String qwenReady(String acceleration) {
    return '已就绪 · $acceleration';
  }

  @override
  String get qwenInstallHint =>
      '导入 QAIRT 部署包或 GGUF。GGUF 自动依次尝试 Hexagon NPU、OpenCL GPU 和 CPU。';

  @override
  String qwenModelReady(String license, String size) {
    return '已就绪 · $license · $size';
  }

  @override
  String qwenModelPackage(String license) {
    return '$license · 去审查 Qwen3-4B · QAIRT（NPU）或 GGUF（NPU/GPU/CPU）';
  }

  @override
  String get loadingModel => '正在载入模型...';

  @override
  String get senseVoiceReady => '已就绪 · SM8850 QNN HTP · 完全离线';

  @override
  String get senseVoiceSize => '约 154.5 MiB · SenseVoice INT8 · SM8850 QNN';

  @override
  String get mossGenerating => '正在进行端侧语音推理';

  @override
  String get mossInitializing => '正在初始化 QNN HTP 上下文';

  @override
  String mossReady(String acceleration) {
    return '已就绪 · $acceleration · 48 kHz · 中文/英文/日文';
  }

  @override
  String loadSettingsFailed(String error) {
    return '加载设置失败：$error';
  }

  @override
  String get settingsWriteFailed => '设置文件写入失败';

  @override
  String providerSaved(String provider) {
    return '$provider 配置已保存';
  }

  @override
  String saveFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String connectionTestFailed(String error) {
    return '连接测试失败：$error';
  }

  @override
  String get qwenInstalled => 'Qwen3-4B-Instruct-2507 模型已安装并校验完成';

  @override
  String qwenInstallFailed(String error) {
    return 'Qwen3 部署包安装失败：$error';
  }

  @override
  String get offlineModelDeleted => '已删除端侧 AI 模型';

  @override
  String offlineModelDeleteFailed(String error) {
    return '无法删除端侧 AI 模型：$error';
  }

  @override
  String get senseVoiceInstalled => 'SenseVoice 离线识别模型已安装';

  @override
  String senseVoiceInstallFailed(String error) {
    return 'SenseVoice 下载失败：$error';
  }

  @override
  String get mossImported => 'MOSS QNN HTP 部署包已导入并校验';

  @override
  String mossImportFailed(String error) {
    return 'MOSS QNN 部署包导入失败：$error';
  }

  @override
  String get mossDeleted => '已删除 MOSS-TTS-Nano 端侧模型';

  @override
  String mossDeleteFailed(String error) {
    return '无法删除 MOSS-TTS-Nano：$error';
  }

  @override
  String get mossVoiceChanged => '已切换 MOSS 内置克隆音色';

  @override
  String mossVoiceChangeFailed(String error) {
    return '无法切换 MOSS 音色：$error';
  }

  @override
  String mossPreviewFailed(String error) {
    return 'MOSS-TTS-Nano 试听失败：$error';
  }

  @override
  String get cancel => '取消';

  @override
  String get delete => '删除';

  @override
  String get edit => '编辑';

  @override
  String get send => '发送';

  @override
  String get copy => '复制';

  @override
  String get copied => '已复制到剪贴板';

  @override
  String get regenerate => '重新生成';

  @override
  String get rewrite => '重写';

  @override
  String get rollback => '回溯';

  @override
  String get editAndResend => '编辑并重发';

  @override
  String get deleteMessage => '删除消息';

  @override
  String get deleteMessageConfirm => '确定要删除这条消息吗？';

  @override
  String get rollbackConversation => '回溯对话';

  @override
  String get rollbackConversationConfirm =>
      '将删除这条消息及之后的所有对话记录，相关记忆也会被清除。确定要回溯吗？';

  @override
  String get thinking => '深度思考';

  @override
  String get thinkingProcess => '思考过程';

  @override
  String get editMessageHint => '编辑消息...';

  @override
  String get typing => '正在输入...';

  @override
  String get emptyReply => '（空回复）';

  @override
  String get offlineVoiceInput => '离线语音输入';

  @override
  String get offlineVoiceUnavailable => '设备无离线识别引擎';

  @override
  String get aiResponding => 'AI 正在回复...';

  @override
  String get messageHint => '输入消息...';

  @override
  String get stopGenerating => '停止生成';

  @override
  String get conversations => '对话';

  @override
  String get newConversation => '新建';

  @override
  String get noConversations => '暂无对话';

  @override
  String get startConversationHint => '点击新建开始聊天';

  @override
  String get untitledConversation => '未命名对话';

  @override
  String get deleteConversation => '删除对话';

  @override
  String get deleteConversationConfirm => '确定要删除这个对话吗？此操作不可撤销。';

  @override
  String get justNow => '刚刚';

  @override
  String minutesAgo(int count) {
    return '$count 分钟前';
  }

  @override
  String daysAgo(int count) {
    return '$count 天前';
  }

  @override
  String get charactersTitle => '我的角色';

  @override
  String get deleteCharacter => '删除角色';

  @override
  String deleteCharacterConfirm(String name) {
    return '确定要删除“$name”吗？此操作不可撤销。';
  }

  @override
  String charactersImported(int count) {
    return '成功导入 $count 个角色';
  }

  @override
  String get characterImportFailed => '导入失败，请检查文件格式';

  @override
  String exportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String shareCharacter(String name) {
    return '角色配置：$name';
  }

  @override
  String get shareAllCharacters => '全部角色配置';

  @override
  String get importCharacters => '导入角色';

  @override
  String get exportAll => '导出全部';

  @override
  String get export => '导出';

  @override
  String get createCharacter => '创建角色';

  @override
  String get editCharacter => '编辑角色';

  @override
  String get regularAssistant => '大肥鱼';

  @override
  String get directChat => '无需创建角色，直接开始对话';

  @override
  String get noCharacterSettings => '默认聊天伙伴';

  @override
  String characterSaveFailed(String error) {
    return '角色保存失败：$error';
  }

  @override
  String live2dModelsImported(int count) {
    return 'Live2D 模型已导入，共发现 $count 个模型';
  }

  @override
  String live2dModelImportFailed(String error) {
    return 'Live2D 模型导入失败：$error';
  }

  @override
  String get chooseLive2dModel => '选择 Live2D 模型';

  @override
  String get maoLicenseTitle => '使用内置 Mao 示例模型';

  @override
  String get maoLicenseDescription =>
      '该模型由 Live2D Inc. 提供，使用前必须同意 Cubism 示例模型授权要求。model/Live2d/mao/ReadMe.txt 中包含来源与许可说明。';

  @override
  String get licenseAccepted => '我已阅读并同意';

  @override
  String get maoInstalled => 'Cubism 5 Mao 模型已安装';

  @override
  String maoInstallFailed(String error) {
    return '内置模型安装失败：$error';
  }

  @override
  String get characterName => '姓名';

  @override
  String get characterNameHint => '输入 AI 昵称';

  @override
  String get characterNameRequired => '请输入角色名称';

  @override
  String get gender => '性别';

  @override
  String get genderMale => '男性';

  @override
  String get genderFemale => '女性';

  @override
  String get genderOther => '其他';

  @override
  String get characterSetting => '角色设定';

  @override
  String get characterSettingHelp => '描述角色的背景、性格、身份以及与你的关系等；这些内容会影响对话效果。';

  @override
  String get characterSettingHint => '描述角色的性格、身份、背景等';

  @override
  String get characterSettingRequired => '请输入角色设定';

  @override
  String get characterDescription => '角色简介';

  @override
  String get characterDescriptionHelp => '在角色列表中介绍这个角色，不影响对话效果。';

  @override
  String get characterDescriptionHint => '介绍你的 AI 角色';

  @override
  String get characterGreeting => '角色开场白';

  @override
  String get characterGreetingHint => '请输入角色开场白';

  @override
  String get dialogueStyleExample => '对话风格示例';

  @override
  String get dialogueStyleHelp => '请填写体现 AI 角色说话风格与语气的文本。';

  @override
  String get dialogueStyleHint => '体现角色说话风格的示例';

  @override
  String get userName => '用户名称';

  @override
  String get userNameHint => 'AI 对你的称呼';

  @override
  String get userPersona => '用户聊天人设';

  @override
  String get userPersonaHelp => '描述你在 AI 眼中扮演的身份、性格或经历。';

  @override
  String get userPersonaHint => '描述你在对话中的身份';

  @override
  String get live2dModel => 'Live2D 模型';

  @override
  String get noLive2dModel => '未导入 Live2D ZIP 模型包';

  @override
  String get importLive2dModel => '导入 Live2D ZIP 模型包';

  @override
  String get installMaoModel => '安装内置 Cubism 5 Mao 模型';

  @override
  String get tags => '标签';

  @override
  String get addTag => '添加标签';

  @override
  String get tagNameHint => '输入标签名称';

  @override
  String get confirm => '确认';

  @override
  String offlineSttUnavailable(String error) {
    return '端侧语音识别不可用：$error';
  }

  @override
  String get continuousCallRequiresSpeech => '持续通话需要可用的端侧语音识别和语音合成';

  @override
  String continuousCallStartFailed(String error) {
    return '无法开始持续通话：$error';
  }

  @override
  String continuousCallStopped(String error) {
    return '持续通话已停止：$error';
  }

  @override
  String get noOfflineTtsVoice => '未检测到可用的端侧 TTS 语音包';

  @override
  String offlineTtsUnavailable(String error) {
    return '端侧语音合成不可用：$error';
  }

  @override
  String get restart => '重启';

  @override
  String get restartConversationSubtitle => '清除对话记录，保留角色设定和开场白';

  @override
  String get conversationStyle => '对话风格';

  @override
  String get styleFree => '自由';

  @override
  String get styleDialogue => '纯对话';

  @override
  String get styleAction => '纯动作';

  @override
  String get styleMixed => '混合（自动识别）';

  @override
  String get providerAndModel => '平台与模型';

  @override
  String get apiProvider => 'API 平台';

  @override
  String providerNotConfigured(String provider) {
    return '$provider（未配置）';
  }

  @override
  String get notConfigured => '未配置';

  @override
  String get chatModel => '对话模型';

  @override
  String get reasoningModelHint => '推理模型，自动启用推理管线';

  @override
  String get restartStory => '重启剧情';

  @override
  String get restartStoryConfirm => '确定要重启剧情吗？所有对话记录将被清除，但角色设定和开场白会保留。';

  @override
  String get stopReading => '停止朗读';

  @override
  String get readLastReply => '端侧朗读上一条回复';

  @override
  String get autoReadReplies => '自动朗读回复';

  @override
  String get autoReadRepliesSubtitle => '回复仍在生成时逐句合成，不必等整段完成';

  @override
  String get noOfflineTtsPack => '设备无端侧 TTS 语音包';

  @override
  String get characterList => '角色列表';

  @override
  String get settingsSubtitle => 'API 密钥、模型配置';

  @override
  String get hideConversation => '隐藏对话';

  @override
  String get showConversation => '查看对话';

  @override
  String get endContinuousCall => '结束持续通话';

  @override
  String get startContinuousCall => '开始持续通话';

  @override
  String get conversation => '对话';

  @override
  String get startNewConversation => '开始新的对话';

  @override
  String get startNewConversationHint => '输入消息开始聊天，或选择一个角色';

  @override
  String get chooseCharacter => '选择角色';

  @override
  String llmRoute(String acceleration) {
    return 'LLM · $acceleration';
  }

  @override
  String ttsRoute(String acceleration) {
    return 'TTS · $acceleration';
  }

  @override
  String live2dScriptFailed(String error) {
    return 'Live2D 脚本错误：$error';
  }

  @override
  String live2dRuntimeFailed(String error) {
    return 'Live2D 运行时启动失败：$error';
  }

  @override
  String get live2dLoadFailed => 'Live2D 加载失败';

  @override
  String get live2dInvalidStatus => 'Live2D 返回了无效状态';

  @override
  String get callFullDuplex => '免提 · 硬件回声消除（可直接打断）';

  @override
  String get callHalfDuplex => '免提 · 半双工（播放时暂停收音）';

  @override
  String get diagnosticsInvalidJson => '诊断结果不是 JSON 对象';

  @override
  String get micPermissionDenied => '麦克风权限未授予';

  @override
  String get currentOnlinePlatform => '当前在线平台';

  @override
  String get offlineProviderName => '设备离线 AI';

  @override
  String mossPackageIncomplete(String files) {
    return '部署包不完整或已损坏，请检查：$files';
  }

  @override
  String get live2dImportFailed => 'Live2D 模型导入失败，请检查 ZIP 文件。';

  @override
  String get requestRejected => '端侧运行时拒绝了该请求。';

  @override
  String get mossImportClosed => 'MOSS 模型导入已随页面关闭而取消。';

  @override
  String get captureReleased => '录音通道已释放';

  @override
  String get live2dImportUnsupported => '当前平台暂不支持导入 Live2D ZIP';

  @override
  String get live2dNativeListMissing => '原生端没有返回 Live2D 模型列表';

  @override
  String get live2dBuiltinPathMissing => '原生端没有返回内置 Live2D 模型路径';

  @override
  String get live2dZipNotFound => '找不到 ZIP 文件';

  @override
  String live2dZipTooLarge(int limitMb) {
    return 'Live2D ZIP 超过 $limitMb MB 导入限制';
  }

  @override
  String get live2dZipEmpty => 'ZIP 文件为空或格式无效';

  @override
  String get live2dZipTooManyEntries => 'ZIP 文件条目过多';

  @override
  String live2dUnpackedTooLarge(int limitMb) {
    return '解压后模型超过 $limitMb MB 限制';
  }

  @override
  String live2dZipUnsafeEntry(String entry) {
    return 'ZIP 包含越界路径: $entry';
  }

  @override
  String live2dZipUnsupportedLink(String entry) {
    return 'ZIP 包含不支持的链接条目: $entry';
  }

  @override
  String get live2dZipNoModelJson => 'ZIP 中没有 .model3.json';

  @override
  String live2dZipAbsolutePath(String name) {
    return 'ZIP 包含绝对路径: $name';
  }

  @override
  String live2dZipUnsafePath(String name) {
    return 'ZIP 包含不安全路径: $name';
  }

  @override
  String get live2dModelJsonNotObject => 'model3.json 不是 JSON 对象';

  @override
  String get live2dModelJsonVersion => '只支持 Cubism .model3.json Version 3';

  @override
  String get live2dModelJsonFileReferences => 'model3.json 缺少 FileReferences';

  @override
  String get live2dModelJsonMoc => 'model3.json 缺少 Moc 文件引用';

  @override
  String get live2dModelJsonNoTextures => 'model3.json 没有纹理引用';

  @override
  String get live2dTextureReferenceInvalid => '纹理引用格式无效';

  @override
  String live2dMocInvalid(String file) {
    return '$file 不是有效的 moc3 文件';
  }

  @override
  String live2dMocVersionUnsupported(String version) {
    return '当前 Cubism Core 不支持 moc3 版本 $version';
  }

  @override
  String get live2dCdi3Version => 'cdi3.json 的 Version 必须为 3';

  @override
  String live2dReferenceRemote(String ref) {
    return '模型引用了非本地资源: $ref';
  }

  @override
  String live2dReferenceTraversal(String ref) {
    return '模型引用路径越界: $ref';
  }

  @override
  String live2dReferenceConflict(String ref) {
    return '模型资源缺失或大小写冲突: $ref';
  }

  @override
  String live2dReferenceInvalid(String ref) {
    return '模型资源路径无效: $ref';
  }

  @override
  String live2dReferenceMissing(String ref) {
    return '模型资源缺失: $ref';
  }

  @override
  String senseVoiceCheckFailed(String error) {
    return '无法检查 sherpa-onnx 识别模型: $error';
  }

  @override
  String get senseVoiceUnsupported => '当前平台不支持 sherpa-onnx 语音识别';

  @override
  String get senseVoiceModelIncomplete => 'SenseVoice 模型文件不完整';

  @override
  String get senseVoiceImportIncomplete => 'SenseVoice 模型导入未完成';

  @override
  String get voiceDownloadRangeInvalid => '语音模型断点续传范围无效';

  @override
  String voiceDownloadHttp(int status) {
    return '语音模型下载返回 HTTP $status';
  }

  @override
  String get voiceDownloadTruncated => '语音模型连接提前结束，等待断点续传';

  @override
  String get voiceDownloadChecksumFailed => '语音模型 SHA-256 校验失败';

  @override
  String get voiceDownloadSourcesUnavailable => '语音模型下载源均不可用';

  @override
  String get voiceArchiveDirInvalid => '语音识别模型归档目录无效';

  @override
  String get senseVoiceContextIncomplete => 'SenseVoice QNN context 文件不完整';

  @override
  String get voiceDownloadCancelled => '语音模型下载已取消';

  @override
  String get speechStopFirst => '请先停止语音识别';

  @override
  String get senseVoiceNotInstalled => '请先下载 SenseVoice 离线识别模型';

  @override
  String get senseVoiceInstallFirst => '请先安装 SenseVoice 中英文端侧识别模型';

  @override
  String micStopFailed(String error) {
    return '停止麦克风录音失败：$error';
  }

  @override
  String get senseVoiceNoResult => 'SenseVoice QNN 未返回识别结果';

  @override
  String get offlineGenerationStopped => '端侧生成已停止';

  @override
  String get qnnAccelVerified => 'Qualcomm QNN HTP/NPU（已验证）';

  @override
  String get qnnAccelLoadedPending => 'Qualcomm QNN HTP/NPU 已加载，等待首轮执行验证';

  @override
  String get geniexNotLoaded => 'GenieX QAIRT/NPU 尚未加载';

  @override
  String get geniexNotInstalled => 'GenieX QAIRT/NPU 模型尚未安装';

  @override
  String qwenCapabilitiesCheckFailed(String model, String error) {
    return '无法检查 $model QAIRT/NPU 模型：$error';
  }

  @override
  String qwenAndroidOnly(String model) {
    return '$model QAIRT/NPU 模型当前仅支持 Android';
  }

  @override
  String get waitForCurrentReply => '请先等待当前端侧回复完成';

  @override
  String get geniexLoadResultMissing => 'GenieX 没有返回模型加载结果';

  @override
  String get qwenBackendRejected => '拒绝未报告加速器的端侧执行后端';

  @override
  String qwenLoadFailedDetail(String error) {
    return 'Qwen3 端侧模型加载失败：$error';
  }

  @override
  String get offlineModelBusy => '端侧模型正在生成上一条回复';

  @override
  String get qwenEmptyResponse => 'Qwen3 QAIRT/NPU 没有返回文本';

  @override
  String qwenGenerateFailedDetail(String error) {
    return 'Qwen3 QAIRT/NPU 端侧生成失败：$error';
  }

  @override
  String get mossAccelInitialized => 'Qualcomm QNN HTP + ORT CPU · 已初始化';

  @override
  String get mossAccelInitializing => 'QNN HTP 正在初始化';

  @override
  String get mossAccelCandidate => 'QNN HTP 候选 · 尚未执行验证';

  @override
  String mossRuntimeInitFailed(String error) {
    return '无法自动初始化 MOSS QNN 运行时: $error';
  }

  @override
  String get mossRuntimeNotReady => 'Native MOSS runtime 未就绪';

  @override
  String get mossImportAndroidOnly => 'MOSS QNN 模型导入仅支持 Android';

  @override
  String get mossZipImportAndroidOnly => 'MOSS QNN ZIP 导入仅支持 Android';

  @override
  String get mossImportFirst => '请先导入 MOSS QNN HTP v81 部署包';

  @override
  String get mossProviderMissing => 'MOSS-TTS-Nano 未返回有效的执行 provider';

  @override
  String get mossNoAudio => 'MOSS-TTS-Nano 没有生成可播放音频';

  @override
  String get mossAudioInvalid => 'MOSS-TTS-Nano 生成的音频文件无效';

  @override
  String get mossImportBusyWait => '请等待当前模型导入结束';

  @override
  String get mossWavInvalid => 'MOSS-TTS-Nano 输出 WAV 无效';

  @override
  String get mossWavNotPcm => 'MOSS WAV 不是 PCM';

  @override
  String get mossWavPcmInvalid => 'MOSS WAV PCM 参数无效';

  @override
  String get mossWavPcmTruncated => 'MOSS WAV PCM 数据不完整';

  @override
  String editResendFailed(String error) {
    return '编辑重发失败: $error';
  }

  @override
  String get responseInterrupted => 'AI 响应中断，请点击重试';

  @override
  String prepareChatFailed(String error) {
    return '准备对话失败: $error';
  }

  @override
  String get saveUserMessageFailed => '无法保存用户消息';

  @override
  String get qwenModelMissingHint =>
      '请先在“模型与接口”中安装去审查的 Qwen3-4B 模型（QAIRT 部署包或 GGUF）';

  @override
  String apiKeyMissingHint(String provider) {
    return '$provider 尚未配置 API Key；也未检测到已就绪的 Qwen3-4B-Instruct-2507 QAIRT/NPU 模型';
  }

  @override
  String get saveOfflineReplyFailed => '无法保存端侧 AI 回复';

  @override
  String offlineGenerateFailed(String error) {
    return '端侧 AI 生成失败: $error';
  }

  @override
  String stopGenerationFailed(String error) {
    return '停止生成失败: $error';
  }
}
