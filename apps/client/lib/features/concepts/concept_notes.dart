typedef ConceptChoice = ({String label, String feedback});

final class ConceptNote {
  const ConceptNote({
    required this.slug,
    required this.nodeId,
    required this.version,
    required this.title,
    required this.aliases,
    required this.prerequisites,
    required this.principle,
    required this.example,
    required this.question,
    required this.correct,
    required this.choices,
  });

  final String slug;
  final String nodeId;
  final int version;
  final String title;
  final List<String> aliases;
  final List<String> prerequisites;
  final String principle;
  final String example;
  final String question;
  final int correct;
  final List<ConceptChoice> choices;

  String get path => '/concepts/$slug';
}

ConceptNote? noteForNode(String node) =>
    conceptNotes.where((note) => note.nodeId == node).firstOrNull;

ConceptNote? noteForSlug(String slug) =>
    conceptNotes.where((note) => note.slug == slug).firstOrNull;

// The seed pins the identities and prerequisite graph. These short lessons
// and diagnostic choices are authored for offline use in the student app.
const conceptNotes = [
  ConceptNote(
    slug: 'math-linear-equations',
    nodeId: 'math.algebra.linear_equations',
    version: 1,
    title: '一元一次方程',
    aliases: ['一次方程', '等式的性质', '解方程'],
    prerequisites: ['math.arithmetic.signed_numbers'],
    principle:
        '要把未知数单独留在等号一边，可以同时给两边加减相同的数，或同乘、同除一个非零数。移项时符号要改变，因为两边同时加上了这一项的相反数。',
    example: '解 3x + 7 = 1。两边先减 7，得到 3x = −6，再除以 3，得到 x = −2。代回原式，左边等于 1。',
    question: '5x − 4 = 11，x 等于多少？',
    correct: 1,
    choices: [
      (label: '1.4', feedback: '左边有 −4，两边要同时加 4。'),
      (label: '3', feedback: '代回可得 5 × 3 − 4 = 11，左右相等。'),
      (label: '15', feedback: '加 4 后算出的是 5x，还要把两边都除以 5。'),
    ],
  ),
  ConceptNote(
    slug: 'math-signed-numbers',
    nodeId: 'math.arithmetic.signed_numbers',
    version: 1,
    title: '有理数加减',
    aliases: ['负数加减法', '异号相加', '带符号数运算'],
    prerequisites: [],
    principle:
        '两个不同符号的数相加，先比较绝对值。用大的绝对值减小的，结果取绝对值较大那个数的符号。绝对值相同时和为 0。减负数相当于加上它的相反数。',
    example: '算 −9 + 4。从数轴上的 −9 出发，向右移动 4 格，停在 −5。',
    question: '−8 − (−3) 等于多少？',
    correct: 2,
    choices: [
      (label: '−11', feedback: '减去负数相当于加上它的相反数，方向要改变。'),
      (label: '5', feedback: '在 −8 的位置向右走 3 格，还没有到 0。'),
      (label: '−5', feedback: '先写成 −8 + 3。8 比 3 大，取负号，结果是 −5。'),
    ],
  ),
  ConceptNote(
    slug: 'math-distribution',
    nodeId: 'math.algebra.distributive_property',
    version: 1,
    title: '乘法分配律',
    aliases: ['去括号', '展开括号', '分配律'],
    prerequisites: ['math.arithmetic.signed_numbers'],
    principle: '去括号时，括号前的因数要和里面的每一项相乘。负号可以看成乘 −1。',
    example: '展开 −3(a + 2)，分两次相乘，得到 −3a − 6。用 a = 0 检查，原式和结果都是 −6。',
    question: '展开 2 − (x − 4)，结果是什么？',
    correct: 0,
    choices: [
      (label: '6 − x', feedback: '括号前的 −1 乘 −4 得到 4，所以结果是 2 − x + 4。'),
      (label: '−2 − x', feedback: '括号里的 −4 也要乘 −1，注意它的符号。'),
      (label: '6 + x', feedback: '负号也会作用在 x 上，检查 x 的系数。'),
    ],
  ),
  ConceptNote(
    slug: 'math-linear-functions',
    nodeId: 'math.functions.linear_functions',
    version: 1,
    title: '一次函数',
    aliases: ['斜截式', '直线斜率', '纵截距'],
    prerequisites: ['math.algebra.linear_equations'],
    principle: '一次函数写成 y = kx + b，其中 k 不为 0。沿直线向右走一格，纵坐标变化 k。令 x = 0，得到纵截距 b。',
    example: '一条直线经过 (0, 4)，每往右走一格就下降两格。斜率为 −2，纵截距为 4，所以 y = −2x + 4。',
    question: '直线 y = 3x − 5 与纵轴的交点是什么？',
    correct: 2,
    choices: [
      (label: '(3, 0)', feedback: '纵轴上每个点的横坐标都是 0。3 表示斜率。'),
      (label: '(0, 5)', feedback: '令 x = 0 时，常数项的负号要保留。'),
      (label: '(0, −5)', feedback: '代入 x = 0，得到 y = −5。'),
    ],
  ),
  ConceptNote(
    slug: 'math-equation-systems',
    nodeId: 'math.algebra.linear_systems',
    version: 1,
    title: '二元一次方程组',
    aliases: ['代入消元法', '加减消元法', '联立方程'],
    prerequisites: ['math.algebra.linear_equations'],
    principle: '两个方程要同时成立。遇到一正一负、绝对值相同的系数，可以把两个方程相加，消去一个未知数。',
    example: '两个人的钱数和为 18 元，差为 6 元。由 x + y = 18 和 x − y = 6 得 2x = 24，所以 x = 12，y = 6。',
    question: '如果 x + y = 13，x − y = 5，y 等于多少？',
    correct: 1,
    choices: [
      (label: '9', feedback: '9 是 x 的值，题目要找 y。把 x 代回第一个方程。'),
      (label: '4', feedback: '两个方程相减得 2y = 8，所以 y = 4。'),
      (label: '8', feedback: '两式相减时 y − (−y) = 2y，还要除以 2。'),
    ],
  ),
  ConceptNote(
    slug: 'math-pythagorean-theorem',
    nodeId: 'math.geometry.pythagorean_theorem',
    version: 1,
    title: '勾股定理',
    aliases: ['毕达哥拉斯定理', '直角三角形边长关系'],
    prerequisites: [],
    principle: '两条直角边的平方和等于斜边的平方。用这个关系前，先找到直角和它对面的斜边。',
    example: '梯子下端离墙 5 米，上端高度为 12 米。地面与墙垂直，梯子长度的平方是 25 + 144 = 169，长度为 13 米。',
    question: '直角三角形的斜边长 10，一条直角边长 6，另一条直角边长多少？',
    correct: 0,
    choices: [
      (label: '8', feedback: '另一边的平方是 100 − 36 = 64，正的边长就是 8。'),
      (label: '4', feedback: '要先把边长平方再相减，不能直接减两条边。'),
      (label: '64', feedback: '64 是边长的平方。还要取正的平方根。'),
    ],
  ),
  ConceptNote(
    slug: 'math-angle-bisectors',
    nodeId: 'math.geometry.angle_bisectors',
    version: 1,
    title: '角平分线的性质',
    aliases: ['角平分线', '角的等分线'],
    prerequisites: [],
    principle: '角平分线把一个角分成两个相等的角。在角的内部，点到角的两边所在直线的垂直距离相等时，点就在角平分线上。',
    example: '在角内取点 P，向两边所在的直线作垂线，垂足为 M 和 N。若 P 在角平分线上，PM 长 7，则 PN 也长 7。',
    question: 'P 在角平分线上，PM 和 PN 分别是到两边所在直线的垂线段。若 PM = 4，PN 是多少？',
    correct: 1,
    choices: [
      (label: '2', feedback: '平分的是角的大小，不是把垂线段的长度减半。'),
      (label: '4', feedback: '同一个点到角两边所在直线的距离相等。'),
      (label: '8', feedback: '两段垂线等长，不需要相加。'),
    ],
  ),
  ConceptNote(
    slug: 'math-triangle-similarity',
    nodeId: 'math.geometry.triangle_similarity',
    version: 1,
    title: '相似三角形',
    aliases: ['三角形相似', '两角判定', '相似比'],
    prerequisites: [],
    principle: '两组对应角分别相等，就能判定两个三角形相似。相似比比较对应边，面积比等于相似比的平方。',
    example: '把三角形每条边放大到原来的 2 倍，形状不变，底和对应的高都变成 2 倍，面积变成 4 倍。',
    question: '两个相似三角形对应边之比为 2 : 3，按同样顺序，面积之比是多少？',
    correct: 2,
    choices: [
      (label: '2 : 3', feedback: '这是对应边之比。底和高同时改变，面积比要平方。'),
      (label: '9 : 4', feedback: '先按题目给定的顺序，再分别平方。'),
      (label: '4 : 9', feedback: '把 2 和 3 分别平方，得到 4 和 9。'),
    ],
  ),
  ConceptNote(
    slug: 'math-mean-median',
    nodeId: 'math.statistics.mean_median',
    version: 1,
    title: '平均数与中位数',
    aliases: ['算术平均值', '数据集中趋势', '中位数'],
    prerequisites: [],
    principle: '平均数是数据总和除以个数。求中位数要先排序。少数特别高的分数会拉高平均数，中位数通常更能反映中间水平。',
    example: '把 9、3、6、30 排成 3、6、9、30。中位数是中间两个数的平均数 7.5，全部数据的平均数是 12。',
    question: '4、10、6、20、5 的中位数是多少？',
    correct: 0,
    choices: [
      (label: '6', feedback: '从小到大排成 4、5、6、10、20，正中间是 6。'),
      (label: '9', feedback: '9 是全部数据的平均数。中位数要看排序后的中间位置。'),
      (label: '10', feedback: '先按大小排好五个数，再找第三个。'),
    ],
  ),
  ConceptNote(
    slug: 'math-basic-probability',
    nodeId: 'math.probability.equally_likely_outcomes',
    version: 1,
    title: '等可能试验的概率',
    aliases: ['古典概型', '等可能事件', '样本空间'],
    prerequisites: [],
    principle: '基本结果都等可能时，概率等于符合条件的结果数除以全部结果数。先确认每个结果出现的机会相同。例如，均匀骰子的六个点数等可能，不均匀的骰子不能直接用这个方法。',
    example: '袋子里有 3 个红球和 5 个蓝球，大小和质量相同。随机摸一个，摸到红球的概率是 3 / 8。',
    question: '从 1 到 6 的六张编号卡片中等可能地抽一张，抽到大于 4 的数的概率是多少？',
    correct: 1,
    choices: [
      (label: '1 / 2', feedback: '大于 4 不包括 4，只有 5 和 6 符合。'),
      (label: '1 / 3', feedback: '符合的是 5 和 6，共两张。2 / 6 化简得到 1 / 3。'),
      (label: '2 / 5', feedback: '分母要包括全部六种等可能的结果。'),
    ],
  ),
];
