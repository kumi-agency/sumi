use super::*;
use crate::color::{contrast, over};

/// One small diagram of every kind, with the name it gets.
const KINDS: &[(&str, &str)] = &[
    ("flowchart TD\n A[开始] --> B{登录?}\n B -->|是| C[(数据库)]\n subgraph 后端\n C --> D((完成))\n end", "Flowchart"),
    ("graph LR\n a & b --> c", "Flowchart"),
    ("sequenceDiagram\n autonumber\n actor U as 用户\n U->>+S: 打开\n alt 有缓存\n S-->>-U: 304\n else\n S-xU: 失败\n end\n Note over U,S: 注释", "Sequence diagram"),
    ("classDiagram\n class Animal {\n +String name\n +eat() void\n }\n Animal <|-- 狗 : 继承", "Class diagram"),
    ("stateDiagram-v2\n [*] --> 待机\n 待机 --> 运行: 启动\n state 运行 {\n a --> b\n }\n 运行 --> [*]", "State diagram"),
    ("erDiagram\n CUSTOMER ||--o{ ORDER : places\n ORDER {\n int id PK\n }", "Entity relationship diagram"),
    ("gantt\n title 计划\n dateFormat YYYY-MM-DD\n section 开发\n 引擎 :done, a, 2026-12-01, 10d\n 上线 :milestone, after a, 0d", "Gantt chart"),
    ("pie showData title 平台\n \"iOS\" : 45\n \"Android\" : 55", "Pie chart"),
    ("mindmap\n root((sumi))\n  渲染\n   公式\n  平台", "Mind map"),
    ("gitGraph\n commit\n branch develop\n commit id: \"数学\"\n checkout main\n merge develop tag: \"v1\"", "Git graph"),
    ("journey\n title My day\n section Work\n Code: 5: Me, Cat", "User journey"),
    ("timeline\n title History\n 2002 : LinkedIn\n 2004 : Facebook : Google", "Timeline"),
    ("quadrantChart\n x-axis Low --> High\n quadrant-1 Expand\n A: [0.3, 0.6]", "Quadrant chart"),
    ("xychart-beta\n x-axis [jan, feb]\n bar [5000, 6000]\n line [5000, 6000]", "Chart"),
    ("sankey-beta\nCoal,Power,30\nPower,Homes,20", "Sankey diagram"),
    ("requirementDiagram\n requirement r {\n id: 1\n text: must\n }\n element e {\n type: simulation\n }\n e - satisfies -> r", "Requirement diagram"),
    ("C4Context\n Person(a, \"Customer\")\n System(b, \"Bank\")\n Rel(a, b, \"Uses\")", "C4 diagram"),
    ("block-beta\n columns 2\n a b\n a --> b", "Block diagram"),
    ("packet-beta\n 0-15: \"Source Port\"\n 16-31: \"Destination Port\"", "Packet diagram"),
    ("architecture-beta\n group api(cloud)[API]\n service db(database)[Database] in api\n service s(server)[Server] in api\n db:L -- R:s", "Architecture diagram"),
    ("kanban\n Todo\n  [Write docs]\n Done\n  [Ship]", "Kanban board"),
    ("treemap-beta\n\"Drinks\"\n    \"Tea\": 10\n    \"Coffee\": 20", "Treemap"),
    ("radar-beta\n axis a[\"Speed\"], b[\"Power\"], c[\"Skill\"]\n curve x[\"Alice\"]{1, 2, 3}", "Radar chart"),
];

const PALETTES: [Palette; 3] = [
    Palette::LIGHT,
    Palette::DARK,
    // A high contrast theme, with a translucent background.
    Palette {
        text: 0xFFFF_FFFF,
        secondary_text: 0xD1D1_D6FF,
        background: 0xFFFF_FF1A,
        accent: 0x9CC2_FFFF,
        line: 0xFFFF_FF8C,
    },
];

fn texts(layout: &DiagramLayout) -> Vec<&DiagramText> {
    layout
        .items
        .iter()
        .filter_map(|i| match i {
            DiagramItem::Text(t) => Some(t),
            DiagramItem::Path { .. } => None,
        })
        .collect()
}

fn text<'l>(layout: &'l DiagramLayout, wanted: &str) -> &'l DiagramText {
    texts(layout)
        .into_iter()
        .find(|t| t.text() == wanted)
        .unwrap_or_else(|| panic!("no text {wanted:?} in {:?}", layout.label))
}

/// Checks what every drawing relies on.
fn check(layout: &DiagramLayout) {
    assert!(layout.width > 0.0 && layout.height > 0.0);
    assert!(layout.width.is_finite() && layout.height.is_finite());
    assert_eq!(layout.background & 0xFF, 0xFF, "an opaque background");
    assert!(!layout.items.is_empty());
    for item in &layout.items {
        match item {
            DiagramItem::Path {
                commands,
                fill,
                stroke,
            } => {
                assert!(matches!(commands[0], PathCommand::MoveTo { .. }));
                assert!(fill.is_some() || stroke.is_some());
                let mut commands = commands.clone();
                geometry::Transform::IDENTITY.map(&mut commands);
                for command in &commands {
                    let numbers = match *command {
                        PathCommand::MoveTo { x, y } | PathCommand::LineTo { x, y } => vec![x, y],
                        PathCommand::CubicTo {
                            x1,
                            y1,
                            x2,
                            y2,
                            x,
                            y,
                        } => vec![x1, y1, x2, y2, x, y],
                        PathCommand::QuadTo { x1, y1, x, y } => vec![x1, y1, x, y],
                        PathCommand::Close => vec![],
                    };
                    assert!(numbers.iter().all(|n| n.is_finite()), "{command:?}");
                }
            }
            DiagramItem::Text(text) => {
                assert!(text.x.is_finite() && text.y.is_finite() && text.size > 0.0);
                assert!(!text.text().trim().is_empty());
                assert!(text.max_width.is_none_or(|w| w > 0.0));
            }
        }
    }
}

#[test]
fn every_kind_of_diagram() {
    for (source, kind) in KINDS {
        for palette in &PALETTES {
            let l = layout(source, palette).unwrap_or_else(|e| panic!("{kind}: {e}\n{source}"));
            check(&l);
            assert_eq!(l.kind, *kind);
            assert!(l.label.starts_with(kind), "{}", l.label);
            assert!(!texts(&l).is_empty(), "{kind} has labels");
        }
    }
}

#[test]
fn text_can_be_read_in_every_palette() {
    for (source, kind) in KINDS {
        for palette in &PALETTES {
            let l = layout(source, palette).unwrap();
            for text in texts(&l) {
                let shapes = l
                    .items
                    .iter()
                    .take_while(|i| !matches!(i, DiagramItem::Text(t) if std::ptr::eq(t, text)));
                let width = engine::estimated_width(text);
                let x = match text.anchor {
                    TextAnchor::Start => text.x + width / 2.0,
                    TextAnchor::Middle => text.x,
                    TextAnchor::End => text.x - width / 2.0,
                };
                if text.angle != 0.0 {
                    continue;
                }
                let mut under = l.background;
                for shape in shapes {
                    if let DiagramItem::Path {
                        commands,
                        fill: Some(fill),
                        ..
                    } = shape
                    {
                        let outline = geometry::Outline::new(commands).unwrap();
                        if outline.contains(x, text.y - 0.35 * text.size) {
                            under = over(*fill, under);
                        }
                    }
                }
                let ratio = contrast(over(text.color, under), under);
                assert!(ratio >= 3.9, "{kind}: {:?} has {ratio}", text.text());
            }
        }
    }
}

#[test]
fn text_stays_on_the_canvas() {
    for (source, kind) in KINDS {
        let l = layout(source, &Palette::LIGHT).unwrap();
        for text in texts(&l).iter().filter(|t| t.angle == 0.0) {
            let width = engine::estimated_width(text);
            let left = match text.anchor {
                TextAnchor::Start => text.x,
                TextAnchor::Middle => text.x - width / 2.0,
                TextAnchor::End => text.x - width,
            };
            assert!(
                left >= 0.0 && left + width <= l.width,
                "{kind}: {}",
                text.text()
            );
        }
    }
}

#[test]
fn light_text_on_a_light_node_turns_dark() {
    let l = layout("flowchart TD\n A[pink]\n style A fill:#f9f", &Palette::DARK).unwrap();
    assert!(contrast(text(&l, "pink").color, 0xFF99_FFFF) >= 4.5);
}

#[test]
fn labels_know_the_room_in_their_node() {
    let l = layout("flowchart TD\n A[读取用户资料]", &Palette::LIGHT).unwrap();
    let label = text(&l, "读取用户资料");
    let room = label.max_width.expect("the node's width");
    assert!(room >= 6.0 * label.size && room < l.width);
    // A message over a narrow activation bar is not squeezed into it.
    let l = layout(
        "sequenceDiagram\n A->>+B: x\n B->>B: a message to itself\n B-->>-A: y",
        &Palette::LIGHT,
    )
    .unwrap();
    let message = text(&l, "a message to itself");
    assert!(message
        .max_width
        .is_none_or(|w| w >= engine::estimated_width(message)));
}

#[test]
fn a_theme_in_the_source_brings_its_background() {
    let source = "%%{init: {\"theme\": \"forest\"}}%%\nflowchart TD\n A --> B";
    let l = layout(source, &Palette::DARK).unwrap();
    assert_eq!(l.background, 0xF0F8_F0FF);
    let plain = layout("flowchart TD\n A --> B", &Palette::DARK).unwrap();
    assert_eq!(plain.background, Palette::DARK.background);
}

#[test]
fn an_authors_description_is_the_label() {
    let l = layout(
        "flowchart TD\n accTitle: Login\n accDescr: How a user logs in\n A --> B",
        &Palette::LIGHT,
    )
    .unwrap();
    assert_eq!(l.label, "Flowchart: Login: How a user logs in");
    let l = layout("flowchart TD\n A --> B", &Palette::LIGHT).unwrap();
    assert_eq!(l.label, "Flowchart. A, B");
}

#[test]
fn what_cannot_be_drawn_is_an_error() {
    for source in [
        "",
        "   \n",
        "%% only a comment",
        "not a diagram",
        "zzzDiagram\n a",
        "pie\n \"A\" : x",
    ] {
        assert!(layout(source, &Palette::LIGHT).is_err(), "{source:?}");
    }
    let long = "flowchart TD\n".to_owned() + &"A --> B\n".repeat(MAX_SOURCE_LEN / 8);
    assert!(layout(&long, &Palette::LIGHT).is_err());
    // Too many edges, and too tall.
    for source in [
        "flowchart TD\n".to_owned() + &"A --> B\n".repeat(501),
        "sequenceDiagram\n".to_owned() + &"A->>B: hi\n".repeat(1000),
    ] {
        let error = layout(&source, &Palette::LIGHT).unwrap_err();
        assert_eq!(error.message, "the diagram is too large");
    }
}

#[test]
fn deep_nesting_does_not_overflow_the_stack() {
    let mut mindmap = "mindmap\n".to_owned();
    for depth in 1..200 {
        mindmap.push_str(&" ".repeat(depth));
        mindmap.push_str("n\n");
    }
    let subgraphs = format!(
        "flowchart TD\n{}A-->B\n{}",
        "subgraph s\n".repeat(400),
        "end\n".repeat(400)
    );
    // On a thread with little stack, as in an app extension.
    std::thread::Builder::new()
        .stack_size(128 * 1024)
        .spawn(move || {
            for source in [mindmap, subgraphs] {
                let _ = layout(&source, &Palette::LIGHT);
            }
        })
        .unwrap()
        .join()
        .unwrap();
}

#[test]
fn svg_holds_shapes_and_text_only() {
    let l = layout(
        "flowchart TD\n A[\"<script>alert(1)</script>\"] -.-> B[**b** & c]\n \
         click A href \"javascript:alert(1)\"\n click B call f()",
        &Palette::LIGHT,
    )
    .unwrap();
    let out = to_svg(&l);
    assert!(out.starts_with("<svg ") && out.ends_with("</svg>"));
    for bad in ["<script", "javascript:", "onclick", "href", "NaN", "inf"] {
        assert!(!out.contains(bad), "{bad} in {out}");
    }
    assert!(out.contains("stroke-dasharray=\"2 4\""), "{out}");
    // What it writes, it can read back.
    let again = svg::read(&out, l.background).unwrap();
    assert_eq!(again.items.len(), l.items.len() + 1, "and the background");
}

mod fuzz {
    use super::*;
    use proptest::prelude::*;

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(400))]

        /// Lines of any diagram under the header of any other, some of them
        /// cut short: laid out or refused, but never a panic.
        #[test]
        fn mixed_up_sources(
            header in 0..KINDS.len(),
            lines in prop::collection::vec((0..KINDS.len(), 0usize..8, 0usize..60, 1usize..4), 0..12),
        ) {
            let mut source = KINDS[header].0.lines().next().unwrap().to_owned();
            for (kind, line, cut, repeat) in lines {
                let all: Vec<&str> = KINDS[kind].0.lines().collect();
                let line: String = all[line % all.len()].chars().take(cut).collect();
                for _ in 0..repeat {
                    source.push('\n');
                    source.push_str(&line);
                }
            }
            match layout(&source, &Palette::DARK) {
                Ok(l) => {
                    check(&l);
                    prop_assert!(svg::read(&to_svg(&l), l.background).is_some());
                }
                Err(e) => prop_assert!(!e.message.contains("internal error"), "{e}\n{source}"),
            }
        }
    }
}
