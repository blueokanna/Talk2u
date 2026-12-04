// ML Kit returns English labels independently of the device locale.
const chinesePhotoLabels = {
  'cat': '猫',
  'dog': '狗',
  'pet': '宠物',
  'animal': '动物',
  'bird': '鸟',
  'flower': '花',
  'plant': '植物',
  'tree': '树',
  'sky': '天空',
  'beach': '海滩',
  'mountain': '山',
  'water': '水面',
  'sunset': '日落',
  'food': '食物',
  'meal': '餐食',
  'coffee': '咖啡',
  'fruit': '水果',
  'vehicle': '车辆',
  'car': '汽车',
  'bicycle': '自行车',
  'building': '建筑',
  'room': '房间',
  'table': '桌子',
  'plant pot': '花盆',
  'person': '人',
  'crowd': '人群',
  'clothing': '衣物',
  'screenshot': '屏幕截图',
  'document': '文档',
};
final _chinese = RegExp(
  r'^(?:(?:请你?|帮我|打开(?:我的)?相册|看(?:一下|看)(?:我的相册)?|查一下|总结一下|我想知道)[，,\s]*)*'
  r'(?:我(?:的相册里?)?)?(今天|昨天|前天|\d{4}年\d{1,2}月\d{1,2}日|\d{4}-\d{2}-\d{2})(?:我)?(?:都)?'
  r'(?:拍(?:摄)?(?:了|过|的)?(?:哪些|什么|多少|几张)?(?:的)?照片|拍(?:摄)?(?:了|过)(?:些)?什么|的照片(?:里)?(?:都)?(?:有(?:哪些|什么)(?:内容)?))$',
);
final _english = RegExp(
  r'^what (?:photos|pictures) did i take (?:on )?(today|yesterday|the day before yesterday|\d{4}-\d{2}-\d{2})$',
  caseSensitive: false,
);

int? photoQueryDaysAgo(String text, {DateTime? today}) {
  if (text.length > 100) return null;
  final value = text.trim().replaceFirst(RegExp(r'[？?！!。.]+$'), '').trim();
  final day = (_chinese.firstMatch(value) ?? _english.firstMatch(value))?[1]
      ?.toLowerCase();
  switch (day) {
    case null:
      return null;
    case '今天':
    case 'today':
      return 0;
    case '昨天':
    case 'yesterday':
      return 1;
    case '前天':
    case 'the day before yesterday':
      return 2;
  }
  final parts = RegExp(
    r'\d+',
  ).allMatches(day).map((m) => int.parse(m[0]!)).toList();
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  if (date.month != parts[1] || date.day != parts[2]) return null;
  final now = today ?? DateTime.now();
  return DateTime.utc(now.year, now.month, now.day).difference(date).inDays;
}
