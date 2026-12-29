import 'video_models.dart';

typedef LessonStep = (String, String, String);
typedef LessonScript = ({
  LessonStep concept,
  LessonStep setup,
  LessonStep solve,
  LessonStep check,
  LessonStep contrast,
  LessonStep challenge,
  LessonStep transfer,
  String technique,
  String pitfall,
  int diagramStep,
});

const lessonScripts = <VideoFocus, LessonScript>{
  VideoFocus.angle: (
    concept: (
      '先把起点对齐',
      '向量可以平移。把两个箭头的尾部放在一起，取不超过平角的夹角。',
      r'0^\circ \leq \theta \leq 180^\circ',
    ),
    setup: (
      '先算模长的积',
      '两个向量的模长为 4 和 5，夹角为 120°。先把长度相乘。',
      r'|\vec a||\vec b|=4\times 5=20',
    ),
    solve: (
      '再看方向',
      '120° 是钝角，余弦为负。把 20 乘以这个余弦，得到数量积。',
      r'\vec a\cdot\vec b=20\cos120^\circ=-10',
    ),
    check: (
      '检查符号',
      '钝角时，第一个向量在另一个向量方向上的投影为负。答案若是正数，要回看夹角。',
      r'4\cos120^\circ=-2',
    ),
    contrast: (
      '换成锐角比较',
      '保持两条向量的长度 4、5，改成 60°。模长积不变，余弦变号，数量积也变号。',
      r'\vec a\cdot\vec b=20\cos60^\circ=10',
    ),
    challenge: (
      '极化恒等式',
      '已知 AB 长为 8，M 为其中点。用 PM 和方向相反的 MA、MB 表示从 P 指向两端的向量，交叉项相消。',
      r'\vec{PA}\cdot\vec{PB}=PM^2-16',
    ),
    transfer: (
      '动点的最小值',
      '让 P 在距 M 为 3 的直线上移动。PM 在垂足处最短，代回上式就得到最小数量积。',
      r'PM^2-16\geq 3^2-16=-7',
    ),
    technique: '几何条件给出夹角时，先判断数量积的符号，再算数值。',
    pitfall: '两个箭头首尾相接时，图中的内角可能是所求夹角的补角。',
    diagramStep: 3,
  ),
  VideoFocus.coordinates: (
    concept: ('先分清两个坐标', '两个非零向量垂直时，横坐标的积与纵坐标的积相加为零。', r'x_1x_2+y_1y_2=0'),
    setup: (
      '把条件写成等式',
      '向量 (2, 3) 与 (t, −4) 垂直。先对齐横坐标和纵坐标再相乘，负号跟着坐标走。',
      r'2t+3\times(-4)=0',
    ),
    solve: (
      '移项再相除',
      '第二项为负 12，移到等号右边变为正数。两边再同时除以 2。',
      r'2t-12=0\Rightarrow t=6',
    ),
    check: (
      '代回验证',
      '把 6 代回原来的两个向量。两项互为相反数，满足垂直条件。',
      r'2\times 6+3\times(-4)=0',
    ),
    contrast: (
      '把未知数换到纵坐标',
      '若 (−3, 2) 与 (6, s) 垂直，负号在横坐标中。把两对坐标的乘积相加后解方程。',
      r'-18+2s=0\Rightarrow s=9',
    ),
    challenge: (
      '用垂直找投影点',
      'P(4, 1) 在直线 y = 2x 上的垂足记为 H(t, 2t)。PH 与直线的方向向量垂直。',
      r'(t-4,2t-1)\cdot(1,2)=0',
    ),
    transfer: (
      '求投影并验算',
      '合并同类项得到 5t = 6。垂足的纵坐标是横坐标的两倍，代回数量积恰好为零。',
      r'H=\left(\frac65,\frac{12}5\right)',
    ),
    technique: '把垂直条件写在坐标算式前，最后用解出的数值代回。',
    pitfall: '判定垂直时要先确认两个向量均非零。',
    diagramStep: 2,
  ),
  VideoFocus.factorPair: (
    concept: (
      '看清和与积',
      '展开两个一次式。常数项来自两个数相乘，一次项系数来自它们相加。',
      r'(x+a)(x+b)=x^2+(a+b)x+ab',
    ),
    setup: (
      '列出因数对',
      '分解 x² + 7x + 12。常数项与一次项系数都为正，候选的两个整数都为正。',
      r'12=1\times12=2\times6=3\times4',
    ),
    solve: (
      '只保留和为 7 的一对',
      '三对数的和依次为 13、8、7。取最后一对，各填入一个括号。',
      r'x^2+7x+12=(x+3)(x+4)',
    ),
    check: ('展开看中间项', '只看首尾项会漏掉错误。交叉相乘得到的两项之和应为 7x。', r'3x+4x=7x'),
    contrast: (
      '同一个常数项',
      '换成 x² + 8x + 12。因数对仍在原列表中，但和为 8 的一对变成了 2 和 6。',
      r'x^2+8x+12=(x+2)(x+6)',
    ),
    challenge: (
      '四次式先换元',
      '要分解 x⁴ − 13x² + 36，先把 x² 看作整体 t。寻找乘积为 36、和为 −13 的两个数。',
      r't^2-13t+36=(t-4)(t-9)',
    ),
    transfer: (
      '换回后继续分解',
      '把 t 换回 x²，两个括号都是平方差，都可以继续分解。',
      r'(x-2)(x+2)(x-3)(x+3)',
    ),
    technique: '先用常数项列出因数对，再比较和与一次项系数。',
    pitfall: '仅检查常数项不能区分不同的因数对。',
    diagramStep: 1,
  ),
  VideoFocus.signs: (
    concept: (
      '积的符号决定同异号',
      '两个数的积为正时同号，积为负时异号。同号时再看和的符号。',
      r'ab>0,\ a+b<0\Rightarrow a<0,\ b<0',
    ),
    setup: (
      '先确定两个负号',
      '分解 x² − 7x + 10。两个数的积为正、和为负，所以两个括号里都填减号。',
      r'a+b=-7,\quad ab=10',
    ),
    solve: (
      '选负数对',
      '10 的正因数对是 1 与 10、2 与 5。改成负数后，只有 −2 与 −5 的和是 −7。',
      r'x^2-7x+10=(x-2)(x-5)',
    ),
    check: (
      '把易错写法展开',
      '若误写成两个加号，常数项仍是 10。但中间项变成正的 7x，和原式冲突。',
      r'(x+2)(x+5)=x^2+7x+10',
    ),
    contrast: (
      '常数项改成负数',
      '分解 x² − 3x − 10。两个数异号，要使和为负，绝对值更大的 5 取负号。',
      r'x^2-3x-10=(x+2)(x-5)',
    ),
    challenge: (
      '首项带负号',
      '分解 −2x² + 6x + 20。先提取 −2，括号里的每项都要除以 −2。',
      r'-2(x^2-3x-10)',
    ),
    transfer: (
      '逆向检查每一项',
      '取 2 与 −5，保留括号前的 −2。还原一次项时，−3x 乘 −2 恰好为 6x。',
      r'-2(x+2)(x-5)',
    ),
    technique: '先写两个数的积和它们的和，判断符号后再试数字。',
    pitfall: '提出负公因数时，不能只给第一项变号。',
    diagramStep: 1,
  ),
  VideoFocus.domain: (
    concept: ('从原分母开始', '分式有意义，原分母就不能等于零。先写限制，再约分。', r'\frac AB\quad (B\ne0)'),
    setup: (
      '拆开分母',
      '要化简 (x − 4)/(x² − 16)，先把分母改写为两个一次因式的积。',
      r'x^2-16=(x-4)(x+4)',
    ),
    solve: (
      '分别排除零点',
      '两个因式中只要有一个为零，原分式就没有意义。因此两个零点都要排除。',
      r'x\ne4,\quad x\ne-4',
    ),
    check: (
      '约分后保留限制',
      '在原来的范围内，可以约去公因式 x − 4。约掉的因式仍然决定原式能否取值。',
      r'\frac{x-4}{x^2-16}=\frac1{x+4}\quad(x\ne\pm4)',
    ),
    contrast: (
      '分母是完全平方',
      '若分母换成 x² − 8x + 16，两个因式相同。此时只排除一个数，不用排除 −4。',
      r'(x-4)^2\ne0\Rightarrow x\ne4',
    ),
    challenge: (
      '分式作除数',
      '计算 1/(x − 1) 除以 (x − 2)/(x + 1)。两个原分母不能为零，除数本身也不能为零。',
      r'x\ne1,\quad x\ne-1,\quad x\ne2',
    ),
    transfer: (
      '倒数会藏起一个限制',
      '把除法改成乘以倒数。原来的 x + 1 移到分子，仍要保留 x 不能取 −1 的限制。',
      r'\frac{x+1}{(x-1)(x-2)}\quad(x\ne\pm1,2)',
    ),
    technique: '先把原分母的零点写在旁边，化简后原样带回。',
    pitfall: '约分后的分母可能漏掉原先不能取的数。',
    diagramStep: 2,
  ),
  VideoFocus.roots: (
    concept: (
      '先定检验标准',
      '解分式方程时，先列出使原分母为零的值。去分母求出的候选值必须通过这道检查。',
      r'x-2\ne0\Rightarrow x\ne2',
    ),
    setup: (
      '每一项都乘公分母',
      '解 3/(x − 2) = 1 + 3/(x − 2)。左右同乘 x − 2，常数 1 也要乘。',
      r'3=(x-2)+3',
    ),
    solve: (
      '找出候选值',
      '等式两边同时减去 3，得到 x − 2 等于零。这一步只给出一个候选值。',
      r'x-2=0\Rightarrow x=2',
    ),
    check: ('把候选值代回', '把 2 代回原分母，结果为零。这个候选值是增根，原方程无解。', r'2-2=0'),
    contrast: (
      '把左边的 3 换成 5',
      '解 5/(x − 2) = 1 + 3/(x − 2)。这次得到 4，原分母为 2，代回两边都是 5/2。',
      r'5=(x-2)+3\Rightarrow x=4',
    ),
    challenge: (
      '含参时找无解条件',
      '方程 1/(x − 1) = m/(x² − 1) 中，先排除 1 和 −1，再同乘 x² − 1。',
      r'x+1=m\Rightarrow x=m-1',
    ),
    transfer: (
      '检查两个禁取值',
      '整式方程对任意实数 m 都只有一个候选值。当它等于 1 或 −1 时，原分式方程无解。',
      r'm-1=\pm1\Rightarrow m\in\{0,2\}',
    ),
    technique: '写下禁取值，再去分母、求候选值、代回原式检验。',
    pitfall: '去分母时，等式中的常数项也要乘公分母。',
    diagramStep: 3,
  ),
  VideoFocus.ratio: (
    concept: (
      '辨认角平分线',
      '在三角形 ABC 中，AD 平分角 A，D 在 BC 上。先把靠近 B 的 BD 与 AB 对应，再把 DC 与 AC 对应。',
      r'\frac{BD}{DC}=\frac{AB}{AC}',
    ),
    setup: (
      '把两段换成份数',
      '若 AB 为 6，AC 为 9，BC 为 10，先把两条邻边的比化简。BD 占两份，DC 占三份。',
      r'BD:DC=6:9=2:3',
    ),
    solve: (
      '从总长算一份',
      'BC 由 BD 和 DC 拼成，合计五份。每份长 2，BD 占两份，所以长 4。',
      r'BD=10\times\frac2{2+3}=4',
    ),
    check: (
      '用比例和总长验证',
      '余下的 DC 长 6，两段相加等于 10。两段长度比应与原来的邻边比相同。',
      r'\frac46=\frac69',
    ),
    contrast: (
      '反过来求邻边',
      '若 BD 与 DC 的比为 3 比 4，且 AC 为 12。AC 对应四份，每份长 3，AB 对应三份。',
      r'AB=12\times\frac34=9',
    ),
    challenge: (
      '用周长反推',
      'AD 平分角 A，BD = 4，DC = 5，三角形 ABC 的周长为 27。先从周长中减去底边，得到邻边和。',
      r'AB+AC=27-(4+5)=18',
    ),
    transfer: (
      '分配邻边和',
      '两条邻边之比为 4 比 5，把 18 分成九份，每份为 2。较短的 AB 对应较短的 BD。',
      r'AB=8,\quad AC=10',
    ),
    technique: 'BD 对 AB，DC 对 AC。求整边的一部分时，分母要用总份数。',
    pitfall: '把 BD 与 DC 的比当成 BD 与 BC 的比，会漏加一段。',
    diagramStep: 2,
  ),
  VideoFocus.midpoint: (
    concept: (
      '分角和分边是两种条件',
      '在三角形 ABC 中，AD 平分角 A，AM 为中线。只有 M 按定义把 BC 等分。',
      r'BM=MC=\frac{BC}{2}',
    ),
    setup: (
      '先定位中点',
      '若 AB 为 4，AC 为 6，BC 为 8，则中点 M 与 B 的距离是 4。接着比较角平分线的落点。',
      r'BM=8/2=4',
    ),
    solve: (
      '再定位角平分线',
      '邻边 AB 较短，D 靠近 B。按 2 比 3 分配底边，BD 长 16/5，小于 4。',
      r'BD=8\times\frac25=\frac{16}5',
    ),
    check: (
      '量出两个落点的距离',
      'B、D、M、C 依次位于同一直线上。用 BM 减去 BD，就得到两落点之间的距离。',
      r'DM=4-\frac{16}5=\frac45',
    ),
    contrast: (
      '换成两腰相等',
      '若 AB 与 AC 都为 5，BC 仍为 8，角平分线按 1 比 1 分割底边，D 才与中点 M 重合。',
      r'BD=DC=4',
    ),
    challenge: (
      '面积为什么有两种比',
      '过 D 向 AB、AC 作垂线。D 在角平分线上，所以两条垂线段相等。分别用 AB、AC 作底，得到面积比。',
      r'\frac{S_{\triangle ABD}}{S_{\triangle ACD}}=\frac{AB}{AC}',
    ),
    transfer: (
      '换底完成证明',
      '改用 BD、DC 作底，两三角形共用从 A 到 BC 的高。所以两段之比等于邻边之比。若 D 是中点，可反推两腰相等。',
      r'\frac{BD}{DC}=\frac{AB}{AC}',
    ),
    technique: '草图上分别标出等角和等线段，保留两个交点直到证实它们重合。',
    pitfall: '角平分线等分的是角，不能直接把对边除以二。',
    diagramStep: 1,
  ),
};
