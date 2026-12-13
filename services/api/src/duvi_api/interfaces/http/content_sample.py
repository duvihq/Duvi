# ruff: noqa: RUF001
from duvi_api.interfaces.http.content_package import Criterion, NodeLesson, Package, Question

SAMPLE = Package(
    schema_version=1,
    package="arithmetic-sequences",
    version=1,
    title="高中数学：等差数列的公差与通项",
    provenance="Duvi 原创高中数学练习。评分标准仅供教学示例，不是官方评分标准。",
    artifacts=[
        NodeLesson(
            kind="node_lesson",
            node="arithmetic-sequences",
            title="用已知项求等差数列的通项",
            text="先用两项之差除以项数之差，求出公差；再代入通项公式求首项。",
        ),
        Question(
            kind="question",
            id="arithmetic-sequence-example",
            nodes=["arithmetic-sequences"],
            prompt_latex=r"已知等差数列 $\{a_n\}$ 满足 $a_3=7$，$a_7=19$。求公差及通项公式。",
            worked_solution_latex=(
                r"由 $a_7-a_3=4d$，得 $d=\frac{19-7}{4}=3$。"
                "\n"
                r"由 $a_3=a_1+2d$，得 $a_1=1$，所以 $a_n=3n-2$（$n\ge 1$）。"
            ),
            validation_record="original-sample-v1",
            error_tags=["common-difference"],
            rubric=[
                Criterion(
                    id="common-difference",
                    description="列出两项之差并求出公差。",
                    evidence=r"写出 $a_7-a_3=4d$，求得 $d=\frac{19-7}{4}=3$。",
                    points=1,
                ),
                Criterion(
                    id="general-term",
                    description="求出首项并写出通项公式。",
                    evidence=r"求得 $a_1=1$，写出 $a_n=3n-2$（$n\ge 1$）。",
                    points=1,
                ),
            ],
        ),
    ],
)
