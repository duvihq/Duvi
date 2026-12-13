from duvi_api.interfaces.http.content_package import Asset, Criterion, NodeLesson, Package, Question

SAMPLE = Package(
    schema_version=1,
    package="linear-equations",
    version=1,
    title="Linear Equations: Balance Both Sides",
    provenance="Original Duvi sample; illustrative rubric, not an official marking scheme.",
    artifacts=[
        NodeLesson(
            kind="node_lesson",
            node="linear-equations",
            title="Balance both sides",
            text="Apply the same inverse operation to both sides to preserve equality.",
        ),
        Question(
            kind="question",
            id="balance-example",
            nodes=["linear-equations"],
            prompt_latex=r"\text{Solve }3x+5=17.",
            worked_solution_latex=r"3x=17-5=12,\quad x=\frac{12}{3}=4.",
            validation_record="original-sample-v1",
            error_tags=["inverse-operation"],
            rubric=[
                Criterion(
                    id="isolate-term",
                    description="Subtract 5 from both sides.",
                    evidence="Writes 3x = 12 or an equivalent equation.",
                    points=1,
                ),
                Criterion(
                    id="solve",
                    description="Divide both sides by 3.",
                    evidence=r"Writes $x=\frac{12}{3}=4$.",
                    points=1,
                ),
            ],
            figures=[Asset(key="samples/balance-diagram.svg", version=1)],
        ),
    ],
)
