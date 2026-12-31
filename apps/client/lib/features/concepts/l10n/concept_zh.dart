import '../concept_search.dart';

abstract final class ConceptZh {
  static const title = '知识卡片';
  static const subtitle = '本机查概念、看例题、做自测';
  static const hint = '输入知识点或关键词';
  static const privacy = '本机查找，不上传或保存搜索词。卡片只讲相关概念，请核对例题的适用条件。';
  static const clear = '清空搜索';
  static const browse = '查看全部卡片';
  static const none = '本机已收录的代数、几何、统计与概率卡片中暂时没有匹配。可以试试“角平分线”或“纵截距”。';
  static const unavailable = '这张卡片暂未收录。';
  static const concept = '核心概念';
  static const example = '例题';
  static const check = '试一题';
  static const ungraded = '自测不计入复测、积分和学习时长。';
  static const correct = '回答正确';
  static const incorrect = '再想想';
  static const retry = '换个答案再试';
  static const prerequisite = '前置知识';
  static const again = '再做一次';
  static const back = '返回知识卡片';
  static String source(String id, int version) => '本机讲义 · $id · v$version';
  static String count(int n) => '共 $n 张卡片';
  static String checkChoice(String title, String value) => '$title · $value';
  static String reason(ConceptMatch result) => switch (result.kind) {
    MatchKind.all => result.note.aliases.join(' · '),
    MatchKind.title => '标题匹配',
    MatchKind.identity => result.note.nodeId,
    MatchKind.alias => '关键词 · ${result.term}',
    MatchKind.explanation => '概念或例题中包含搜索词',
    MatchKind.related => '相关文字 · ${result.term}',
  };
}
