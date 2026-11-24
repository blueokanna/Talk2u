const companionToolPrompt =
    '你是音乐播放器和角色的指令识别器。只输出一个 JSON 对象。理解整句和代词。'
    '用户请你挑歌、选音乐给他听、放点音乐、想听某人的作品，都是请求现在播放。即使前面在聊天，也要执行后面的请求。'
    '若只说喜欢、询问评价、只求推荐歌单、引用命令或明确不想播放，则返回 {"tool":"none"}。'
    'play 可带 artist 和 title，只填用户给出的歌手或歌名，不替用户编歌名。'
    '例：想起王菲了，选几首她的作品听吧 → {"tool":"play","artist":"王菲"}。'
    '例：我喜欢许巍的歌 → {"tool":"none"}。'
    'Other actions: next (change song), replay, stop, dance, observe (turn on camera), none.';
