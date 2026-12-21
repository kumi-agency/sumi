import Foundation
import SumiReaderKit
import XCTest

final class CustomThemeTests: XCTestCase {
    func testAThemeFileReadsBackAsANewThemeWithTheSameLook() throws {
        let theme = CustomTheme.sepia(name: "Paper")
        let read = try CustomTheme.read(theme.fileData())
        XCTAssertNotEqual(read.id, theme.id, "an imported theme is a theme of its own")
        var same = read
        same.id = theme.id
        XCTAssertEqual(same, theme)
        XCTAssertEqual(theme.fileName, "Paper.sumitheme")
    }

    func testReadsAFileWrittenByHand() throws {
        let json = """
        {
          "format": "sumi-theme",
          "name": "  Night  ",
          "font": "monospaced",
          "lineSpacing": 9,
          "lineWidth": 10,
          "light": { "text": "#111111", "background": "#FFFFFF", "accent": "#0055FF", "code": "#EEEEEE" }
        }
        """
        let theme = try CustomTheme.read(Data(json.utf8))
        XCTAssertEqual(theme.name, "Night")
        XCTAssertEqual(theme.font, .monospaced)
        XCTAssertEqual(theme.lineSpacing, CustomTheme.lineSpacingRange.upperBound, "brought into range")
        XCTAssertEqual(theme.lineWidth, CustomTheme.lineWidthRange.lowerBound)
        XCTAssertNil(theme.dark)
    }

    func testRefusesOtherFiles() {
        XCTAssertThrowsError(try CustomTheme.read(Data("not json".utf8))) {
            XCTAssertEqual($0 as? CustomTheme.ReadError, .notATheme)
        }
        XCTAssertThrowsError(try CustomTheme.read(Data(#"{"name": "x"}"#.utf8))) {
            XCTAssertEqual($0 as? CustomTheme.ReadError, .notATheme)
        }
        let newer = #"{"format": "sumi-theme", "version": 2}"#
        XCTAssertThrowsError(try CustomTheme.read(Data(newer.utf8))) {
            XCTAssertEqual($0 as? CustomTheme.ReadError, .newerVersion(2))
        }
        var theme = CustomTheme.sepia()
        theme.light.accent = "blue"
        XCTAssertThrowsError(try CustomTheme.read(theme.fileData())) {
            XCTAssertEqual($0 as? CustomTheme.ReadError, .badColor("blue"))
        }
    }

    func testColorsAsHex() {
        let rgb = try! XCTUnwrap(CustomTheme.rgb("#FF8000"))
        XCTAssertEqual(rgb.red, 1)
        XCTAssertEqual(rgb.green, 128.0 / 255, accuracy: 0.0001)
        XCTAssertEqual(rgb.blue, 0)
        XCTAssertNil(CustomTheme.rgb("FF8000"))
        XCTAssertNil(CustomTheme.rgb("#FFF"))
        XCTAssertEqual(CustomTheme.hex(red: 1, green: 128.0 / 255, blue: 0), "#FF8000")
        XCTAssertEqual(CustomTheme.hex(red: 2, green: -1, blue: 0.5), "#FF0080")
    }

    func testSpacingAndWidthInPoints() {
        var theme = CustomTheme.sepia()
        theme.lineSpacing = 1.6
        theme.lineWidth = 72
        XCTAssertEqual(theme.extraLineSpacing(textSize: 10), 4, accuracy: 0.0001)
        XCTAssertEqual(theme.readableWidth(textSize: 10), 360)
        theme.lineSpacing = 1
        XCTAssertEqual(theme.extraLineSpacing(textSize: 10), 0, "never less than the font's own spacing")
        theme.lineWidth = nil
        XCTAssertNil(theme.readableWidth(textSize: 10))
    }

    func testFileNamesLeaveOutCharactersFileSystemsRefuse() {
        XCTAssertEqual(CustomTheme.sepia(name: "a/b:c?").fileName, "abc.sumitheme")
        XCTAssertEqual(CustomTheme.sepia(name: "//").fileName, "Theme.sumitheme")
    }

    func testKeepsThemesAndTheOneInUse() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "CustomThemeTests-\(UUID().uuidString)"))
        let themes = CustomThemes(defaults: defaults)
        XCTAssertTrue(themes.all.isEmpty)
        XCTAssertNil(themes.selected)

        var paper = CustomTheme.sepia(name: "Paper")
        themes.save(paper)
        themes.selectedID = paper.id
        XCTAssertEqual(themes.selected?.name, "Paper")

        paper.lineSpacing = 2
        themes.save(paper)
        XCTAssertEqual(themes.all.count, 1, "saving a theme again replaces it")
        XCTAssertEqual(themes.selected?.lineSpacing, 2)

        themes.delete(paper.id)
        XCTAssertTrue(themes.all.isEmpty)
        XCTAssertNil(themes.selectedID, "deleting the theme in use goes back to the reader's look")
    }
}
