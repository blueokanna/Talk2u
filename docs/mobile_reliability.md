# 手机消息接收、内存与界面改进

本次针对 Talk2U 的应用内 AI 回复链路。项目没有运营商 SMS 接收模块；以下改动不涉及 SIM 卡短信。

## 消息接收

- 网络层区分首包等待与后续空闲超时，修复首包原本允许 180/300 秒、底层却在 90/120 秒提前超时的问题。
- 收到供应商完成标记后立即结束本轮读取，不再等 HTTP 连接关闭；有效内容验证成功后只产生一次完成事件。保留与完成原因同帧的最后文本，并识别 Anthropic 的 `max_tokens` 元数据。
- 续写失败向上传播，交给现有重试/中断保存路径处理，避免界面显示续写文字但仅保存原前缀却报告成功。
- Flutter 在读取已保存回复期间保留流式气泡；读取完成后一次性切换消息列表。断流恢复以本轮开始前的 assistant ID 集合区分新回复，避免把重新生成前的旧回复当作成功。
- 终止回调检查会话、轮次和读取代次，旧请求不能覆盖新轮次；Done 之后的迟到错误被忽略。
- 如果持久化读取失败，已收到的文字保留在当前页面并显示错误，不增加完成计数。这类恢复气泡只在内存中，支持复制，不提供需要已保存 ID 的修改/重写操作；重新载入会话后以磁盘记录为准。

对应实现：`lib/src/state/chat_state.dart`、`rust/src/api/transport.rs`、`streaming_handler.rs`、`chat_engine.rs`。

## 内存和空闲开销

- Android 的 `TRIM_MEMORY_UI_HIDDEN` 是可见性变化，数值 20 高于 `RUNNING_CRITICAL` 的 15，但并不代表严重内存压力。新策略排除该信号，正常切换应用不会因此取消合成、卸载模型。真正的低内存和严重压力仍执行缓存/模型释放。
- Aurora 时钟按实际绘制监听器启停。没有极光背景的聊天页不启动这只 ticker；后台、被遮挡的保留路由停止监听并释放背景纹理。恢复时保持相位连续，过期异步光栅结果会释放。
- 网络响应体读取和重试等待会检查取消状态，释放已失去消费者的应用工作线程；单条 SSE 行最多 256 KiB，错误响应体最多 8 KiB，避免超长输入突破限额。

同步 HTTP 请求获取响应头期间，底层 Courierust 没有可用取消句柄，仍依赖其超时退出。取消检查改善的是响应体读取与重试等待，不代表所有底层 socket 都立即关闭。

这些是代码与自动化测试确认的资源行为；没有进行真机 PSS、耗电或帧时间测量，因此不提供内存下降百分比。

## 界面与动画

- 输入区采用一个连续圆角容器，统一语音、文字和发送动作；聚焦时描边使用主题主色，桌面最大宽度 840 dp。
- 空状态调整标题层级、正文行距和主题容器渐变；浅色、深色模式使用同一语义色系。
- 发送/停止和消息操作保持至少 48 dp 触控面积；窄屏、大字体下编辑动作自动换行。
- 共享轴切换位移改为组件自身尺寸的比例；中途减弱动画立即停止，旧内容不再参与焦点和读屏。减弱动画下流式状态使用静态图标。

以下为真实 Flutter 组件搭配示例文字的预览，不包含 Live2D，也不是真机截图：

| 浅色 | 深色 |
| --- | --- |
| [对话预览](previews/chat-light-conversation.png) | [对话预览](previews/chat-dark-conversation.png) |
| [空状态](previews/chat-light-empty.png) | [空状态](previews/chat-dark-empty.png) |

重新生成：`flutter test --no-pub tools/capture_chat_preview_test.dart`。

## 已执行验证

| 检查 | 结果 |
| --- | --- |
| `dart analyze lib test tools/capture_chat_preview_test.dart` | 无问题 |
| `flutter test --no-pub test tools/capture_chat_preview_test.dart` | 231 项通过（含 2 项预览生成） |
| `cargo test --lib`（在 `rust/`） | 210 项通过，2 项原有外网测试忽略 |
| `cargo check --all-targets`（在 `rust/`） | 通过 |
| `./gradlew.bat '-Ptalk2u.requireCubism=false' :app:testDebugUnitTest`（在 `android/`） | 35 项通过，包含 3 项内存策略回归 |
| `git diff --check` | 通过 |

HTTP 回归使用本机 HTTP/2 服务，可验证完成后不等 EOF、空回复报错、续写失败传播，不需要真实 API Key。Flutter 布局检查包含 320 dp / 双倍字体以及三种手机尺寸与键盘展开场景，均是自动化布局测试。

## 真机边界

尚未执行 APK 发布构建、真实供应商联调或 Android 真机待机测试。Android JVM 检查通过项目提供的开关跳过了外部 Cubism SDK 校验，不等于 Live2D 原生发布包已验证。

此次没有增加系统推送、Android 前台保活服务或运营商短信能力。锁屏、Doze、省电策略或系统杀进程仍可能中断正在进行的请求；已保存记录可以重新载入，但不能承诺进程被杀后继续接收。需要在目标手机上验证 Wi-Fi/移动网络切换、长回复、锁屏恢复和重新生成，确认具体设备及供应商的行为。
