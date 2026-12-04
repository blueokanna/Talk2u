const _prefix = r'^(?:(?:请你?|麻烦你?|帮我|给我|能不能|能否|可以|我想知道)\s*)*';
final discussesSearch = RegExp(
  r'^(?:搜索|搜一下)(?:引擎|功能|框|按钮|历史|记录|结果|这个词|是什么意思|是什么|了|过)',
);
final web = RegExp(
  '$_prefix'
  r'(?:上网|联网|网上)?(?:搜一下|搜索|搜一搜|搜搜)|'
  '$_prefix'
  r'(?:上网|联网|在网上)(?:查一下|查查|查找|查)|^(?:please\s+)?(?:search (?:the web|online)(?: for)?|look up online)\b',
  caseSensitive: false,
);
final installed = RegExp(
  '$_prefix'
  r'(?:查(?:一下|查)?|看看)?(?:我(?:的)?|这台)?手机(?:里|上)?(?:有没有(?:安装)?|是否安装了?|装了?没有|查找)(.+)$|^(?:(?:can|could|would) you (?:please )?check (?:if|whether) (.+?) is|(?:is )?(.+?)) installed on (?:my|this) (?:phone|device)$',
  caseSensitive: false,
);
final version = RegExp(
  '$_prefix'
  r'(?:查(?:一下|查)?|看看)?(?:我(?:的)?|这台)?手机(?:里|上)(?:的)?(.+?)(?:的版本(?:号)?(?:是(?:多少|什么))?|是(?:什么|哪个)版本)$',
  caseSensitive: false,
);
final listApps = RegExp(
  '$_prefix'
  r'(?:看看|列出|查一下)?(?:我(?:的)?|这台)?手机(?:里|上)?(?:安装了?|装了?|有)(?:哪些|什么)(?:应用|软件|app)$|^(?:list|show)(?: my)? installed apps$',
  caseSensitive: false,
);
final webInvitation = RegExp(
  r'^(?:你能|能帮我|麻烦|可以|能不能|请|帮我).{0,8}(?:用搜索引擎|去网上|去查资料|在网上搜)|^(?:can|could|would) you (?:please )?(?:search (?:online|the web)|look (?:up|online))\b',
  caseSensitive: false,
);
final appInvitation = RegExp(
  r'^(?:你能|能帮我|麻烦|可以|能不能|请|帮我).{0,10}(?:手机|应用列表).{0,30}(?:版本|装了|安装了|有没有)|^(?:can|could) you check (?:if|whether).+ (?:installed|on my phone)',
  caseSensitive: false,
);
final negative = RegExp(
  r'不要|不用|不必|别去|别搜|别查|别帮|do not|don.t|without',
  caseSensitive: false,
);
final write = RegExp(
  '$_prefix'
  r'(?:卸载|删除|上传|转账|发短信|发微信|发送邮件)|^(?:please )?(?:uninstall|delete|upload|send (?:a |an )?(?:text|email)|transfer money)\b',
  caseSensitive: false,
);
final exportConversation = RegExp(
  '$_prefix'
  r'(?:导出|保存)(?:当前|这段|这个)(?:聊天|对话|会话)(?:记录)?[。！？!?]?$|'
  r'^(?:please\s+)?(?:export|save) (?:this|the current) (?:conversation|chat)(?: history)?[.!?]?$',
  caseSensitive: false,
);
final leadingSearchVerb = RegExp(
  r'^(?:找一找|搜一下|搜索|查找|找找|找一下|搜搜|查一下|查查|搜|找|查|for\b)\s*',
  caseSensitive: false,
);
final requestEnding = RegExp(r'(?:的(?:资料|相关信息))?(?:好吗|可以吗|吗|吧)?[?？!！。\s]*$');

final agentStepSeparator = RegExp(
  r'\r?\n|[；;]|[，,]\s*(?:然后|接着|再(?:帮我)?|then\b)|(?:然后|接着)|\s+(?:and\s+then|then)\s+',
  caseSensitive: false,
);
final agentStepPrefix = RegExp(
  r'^(?:请先\s*|先\s*|first\b[:,]?\s*)',
  caseSensitive: false,
);
