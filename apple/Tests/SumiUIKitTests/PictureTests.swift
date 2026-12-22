#if canImport(UIKit)
import SumiCore
import SumiUIKit
import UIKit
import XCTest

private let markdown = #"""
# 图表预览

一段正文，用来比较字号。Some body text to compare sizes.

```mermaid
flowchart LR
  A[开始] --> B{检查通过？}
  B -->|是| C[合并进 main]
  B -->|否| D[修复并重试]
  D --> B
```

```mermaid
sequenceDiagram
  participant 用户
  participant App
  participant 服务器
  用户->>App: 打开文件
  App->>服务器: 请求数据
  服务器-->>App: 返回结果
  Note over App: 解析并排版
  App-->>用户: 显示图表
```

```mermaid
classDiagram
  Animal <|-- Duck
  Animal <|-- Fish
  Animal : +int age
  Animal : +isMammal() bool
  class Duck{
    +String beakColor
    +swim()
  }
```

```mermaid
pie title 时间分配
  "写代码" : 45
  "测试" : 30
  "文档" : 25
```

```mermaid
gantt
  title 发布计划
  dateFormat YYYY-MM-DD
  section 开发
  解析 :a1, 2026-01-01, 10d
  绘制 :after a1, 12d
  section 测试
  验收 :2026-01-20, 8d
```

```mermaid
stateDiagram-v2
  [*] --> 草稿
  草稿 --> 审阅
  审阅 --> 发布
  发布 --> [*]
```

```mermaid
mindmap
  root((SumiApp))
    平台
      iOS
      Android
    功能
      查找
      导出
```

```mermaid
swimlane
  not supported
```

"""#

final class PictureTests: XCTestCase {
    func testPictures() throws {
        for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            let frame = CGRect(x: 0, y: 0, width: 393, height: 3200)
            let window = UIWindow(frame: frame)
            window.overrideUserInterfaceStyle = style
            window.backgroundColor = .systemBackground
            let view = SumiDocumentView(frame: frame)
            window.addSubview(view)
            window.isHidden = false
            view.setBlocks(parse(markdown: markdown, options: ParseOptions(softBreak: .space, diagrams: true)).blocks)
            view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { window.layer.render(in: $0.cgContext) }
            try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: "/tmp/pictures/ios-\(name).png"))
            window.isHidden = true
        }
    }
}
#endif
