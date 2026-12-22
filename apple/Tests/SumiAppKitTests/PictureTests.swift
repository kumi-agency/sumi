#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import SumiAppKit
import SumiCore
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
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let frame = NSRect(x: 0, y: 0, width: 640, height: 3200)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            let view = SumiDocumentView(frame: frame)
            window.contentView = view
            view.setBlocks(parse(markdown: markdown, options: ParseOptions(softBreak: .space, diagrams: true)).blocks)
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: "/tmp/pictures/mac-\(name).png"))
        }
    }
}
#endif
