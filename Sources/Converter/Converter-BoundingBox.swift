import Quartz

extension Converter {
    
    /// EPSのDataの中から BoundingBox または HiresBoundingBox の値を探し，その範囲と値を返す
    /// Only the header comments of the file itself are read: from the %! line to %%EndComments or the first line that
    /// is not a header comment (DSC): not a %% comment, or one that starts a section or a page (%%BeginProlog,
    /// %%Page:, %%Trailer and the like). The same names in other comments or in an embedded document are not its box.
    /// A box given at the end of the file, (atend), is not read.
    /// - Parameters:
    ///   - data: EPSを読み込んだData
    ///   - hires: HiResBoundingBox の方を読むか否か
    /// - Returns: 指定されたBBoxの範囲と値
    func bboxOf(data: Data, hires: Bool) -> (range: Range<Data.Index>, content: String)? {
        let name = Array(("%%" + (hires ? "HiRes" : "") + "BoundingBox:").utf8)
        var lineStart = data.startIndex
        var firstLine = true
        while lineStart < data.endIndex {
            let lineEnd = data[lineStart...].firstIndex { $0 == 0x0A || $0 == 0x0D } ?? data.endIndex
            let line = data[lineStart..<lineEnd]
            if firstLine {
                guard line.starts(with: Array("%!".utf8)) else { return nil }
                firstLine = false
            } else {
                guard Self.isHeaderComment(line) else { return nil }
                if line.starts(with: name) {
                    var contentStart = lineStart + name.count
                    while contentStart < lineEnd, data[contentStart] == 0x20 || data[contentStart] == 0x09 { contentStart += 1 }
                    let contentRange = contentStart..<lineEnd
                    guard let content = String(data: data.subdata(in: contentRange), encoding: .utf8),
                          content.trimmingCharacters(in: .whitespaces) != "(atend)" else { return nil }
                    return (range: contentRange, content: content)
                }
            }
            // The next line: after LF, CR or CR LF.
            lineStart = lineEnd
            if lineStart < data.endIndex, data[lineStart] == 0x0D {
                lineStart += 1
                if lineStart < data.endIndex, data[lineStart] == 0x0A { lineStart += 1 }
            } else if lineStart < data.endIndex {
                lineStart += 1
            }
        }
        return nil
    }
    
    
    /// Whether a line (without its line break) can be in the header comments of a DSC file: a %% comment that neither
    /// ends them (%%EndComments, with any spaces after it) nor starts a later part of the file, or a comment of one %
    /// followed by a printable ASCII character other than a space (DSC 3.0, 5.1: %GBDNodeName: and the like). A
    /// line of one % and a space or a tab (% prolog) ends them, as any other line does.
    static func isHeaderComment(_ line: Data) -> Bool {
        if let first = line.first, first == 0x25, line.count >= 2 {
            let second = line[line.startIndex + 1]
            if second != 0x25 { return (0x21...0x7E).contains(second) }
        }
        guard let text = String(data: line, encoding: .isoLatin1), text.hasPrefix("%%") else { return false }
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        if trimmed == "%%EndComments" { return false }
        let laterParts = ["%%Begin", "%%End", "%%Page:", "%%PageTrailer", "%%Trailer", "%%EOF", "%%Include"]
        return !laterParts.contains { trimmed.hasPrefix($0) }
    }

    /// gsが出力した bbox のデータにおける BoundingBox および HiResBoundingBox の行（行頭から末尾（改行除く））を読み取る
    /// - Parameters:
    ///   - bboxFilePath: gsが出力したbboxファイルのパス
    /// - Returns: @[Pageの行, BoundingBoxの行, HiResBoundingBoxの行, ... ]
    func extractBoundingBoxLines(from bboxFilePath: String) -> NSArray? {
        guard let bboxFileData = Data(filePath: bboxFilePath) else { return nil }
        
        var result: [String] = []

        let returnCharData = "\n".data(using: .utf8)!
        let pageHeaderData = "\nPage ".data(using: .utf8)!
        let bboxHeaderData = "%%BoundingBox: ".data(using: .utf8)!
        let hiresBboxHeaderData = "%%HiResBoundingBox: ".data(using: .utf8)!
        
        var startIndex = bboxFileData.startIndex

        // bbox file の中から Pageの行，BoundingBoxの行，HiResBoundingBoxの行を前から順に繰り返し探していき，見つからなくなったらループから離脱
        while true {
            if let pageHeaderRange = bboxFileData.range(of: pageHeaderData, options: [], in: startIndex..<bboxFileData.endIndex),
               let pageContentEndIndex = bboxFileData.range(of: returnCharData, options: [], in: pageHeaderRange.upperBound..<bboxFileData.endIndex)?.startIndex,
               let bboxHeaderRange = bboxFileData.range(of: bboxHeaderData, options: [], in: pageContentEndIndex..<bboxFileData.endIndex),
               let bboxEndIndex = bboxFileData.range(of: returnCharData, options: [], in: bboxHeaderRange.upperBound..<bboxFileData.endIndex)?.startIndex,
               let hiresBboxHeaderRange = bboxFileData.range(of: hiresBboxHeaderData, options: [], in: bboxEndIndex..<bboxFileData.endIndex),
               let hiresBboxEndIndex = bboxFileData.range(of: returnCharData, options: [], in: hiresBboxHeaderRange.upperBound..<bboxFileData.endIndex)?.startIndex {
                
                let pageContentRange = pageHeaderRange.startIndex.advanced(by: 1)..<pageContentEndIndex
                guard let pageLine = String(data: bboxFileData.subdata(in: pageContentRange), encoding: .utf8) else { return nil }
                
                let bboxContentRange = bboxHeaderRange.startIndex..<bboxEndIndex
                guard let bboxLine = String(data: bboxFileData.subdata(in: bboxContentRange), encoding: .utf8) else { return nil }
                
                let hiresBboxContentRange = hiresBboxHeaderRange.startIndex..<hiresBboxEndIndex
                guard let hiresBboxLine = String(data: bboxFileData.subdata(in: hiresBboxContentRange), encoding: .utf8) else { return nil }
                
                result += [pageLine, bboxLine, hiresBboxLine]
                
                startIndex = hiresBboxEndIndex
            } else {
                break
            }
        }
        
        return result as NSArray
    }

    /// EPSの BoundingBox および HiResBoundingBox の内容を，指定された内容に置換する
    /// - Parameters:
    ///   - epsPath: EPSのパス
    ///   - boundingBox: 新しいBoundingBoxの内容
    ///   - hiresBoundingBox: 新しいHiResBoundingBoxの内容
    /// - Returns: false when the file lacks one of the two lines (it is then left as it is), or cannot be read or written
    func replaceBBoxOf(epsPath: String, boundingBox: String, hiresBoundingBox: String) -> Bool {
        guard var epsData = Data(filePath: epsPath),
              // The values end the line that holds them: a line break after them would leave an empty line, which
              // ends the header comments (DSC) before the rest of them.
              let bboxData = boundingBox.trimmingCharacters(in: .newlines).data(using: .utf8),
              let hiresBboxData = hiresBoundingBox.trimmingCharacters(in: .newlines).data(using: .utf8) else { return false }

        // An EPS file without both boxes would be given out with neither the size of the page nor the one wanted.
        // Both are found before either is replaced; the later one is replaced first, so the other range still holds.
        guard let bbArea = bboxOf(data: epsData, hires: false),
              let hiresBbArea = bboxOf(data: epsData, hires: true) else { return false }
        for (range, replacement) in [(bbArea.range, bboxData), (hiresBbArea.range, hiresBboxData)]
            .sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
            epsData.replaceSubrange(range, with: replacement)
        }

        return epsData.writeToPath(epsPath)
    }

    
    /// Adds the margins to the bounding boxes of an EPS file. False when the %%BoundingBox cannot be read or found, a
    /// %%HiResBoundingBox that is there cannot be read, the margins take a number out of Int, or the file cannot be
    /// read or written. What can be enlarged is written all the same, as it was before the result was given.
    @discardableResult
    func enlargeBoundingBox(of epsPath: String) -> Bool {
        
        enum BoundingBoxType {
            case boundingBox
            case hiresBoundingBox
            
            var regexPattern: String {
                switch self {
                case .boundingBox:
                    return #"^(\-?\d+) (\-?\d+) (\-?\d+) (\-?\d+)$"#
                case .hiresBoundingBox:
                    return #"^(\-?[\d\.]+) (\-?[\d\.]+) (\-?[\d\.]+) (\-?[\d\.]+)$"#
                }
            }
            
            var regex: NSRegularExpression? {
                try? NSRegularExpression(pattern: regexPattern, options: [])
            }
            
            func checkingResultOf(content: String) -> NSTextCheckingResult? {
                let range = NSRange(location: 0, length: content.nsLength)
                return regex?.firstMatch(in: content, options: [], range: range)
            }
        }
        
        guard var epsData = Data(filePath: epsPath) else { return false }
        // What can be enlarged is written, as before; the result says whether both boxes that are there were.
        var enlarged = true

        if let bbArea = bboxOf(data: epsData, hires: false),
           let match = BoundingBoxType.boundingBox.checkingResultOf(content: bbArea.content) {
            
            let matchingAt = { Int(bbArea.content.substring(with: match.range(at: $0))) }
            guard let match1 = matchingAt(1),
                  let match2 = matchingAt(2),
                  let match3 = matchingAt(3),
                  let match4 = matchingAt(4) else { return false }

            // A box that the margins take out of Int (- and + trap) is left as it is, as one that cannot be read.
            guard let (llx, lly, urx, ury) = enlargedBoundingBox((match1, match2, match3, match4), left: leftMargin,
                                                                 bottom: bottomMargin, right: rightMargin, top: topMargin) else { return false }
            let newContent = "\(llx) \(lly) \(urx) \(ury)"
            guard let newData = newContent.data(using: .utf8) else { return false }

            epsData.replaceSubrange(bbArea.range, with: newData)
        } else {
            enlarged = false
        }

        if let hiresBbArea = bboxOf(data: epsData, hires: true) {
            if let match = BoundingBoxType.hiresBoundingBox.checkingResultOf(content: hiresBbArea.content) {
                let matchingAt = { Double(hiresBbArea.content.substring(with: match.range(at: $0))) }
                guard let match1 = matchingAt(1),
                      let match2 = matchingAt(2),
                      let match3 = matchingAt(3),
                      let match4 = matchingAt(4) else { return false }

                let llx = match1 - Double(leftMargin)
                let lly = match2 - Double(bottomMargin)
                let urx = match3 + Double(rightMargin)
                let ury = match4 + Double(topMargin)
                let newContent = "\(llx) \(lly) \(urx) \(ury)"
                guard let newData = newContent.data(using: .utf8) else { return false }

                epsData.replaceSubrange(hiresBbArea.range, with: newData)
            } else {
                enlarged = false
            }
        }

        guard epsData.writeToPath(epsPath) else { return false }
        return enlarged
    }
    
    /// PDFの特定の1ページの余白をクロップする
    /// - Parameters:
    ///   - pdfPath: 入力PDFパス
    ///   - page: ページ番号(1-index)
    ///   - inputDocument: 入力PDFを読み込んだPDFDocumentオブジェクト
    ///   - addMargin: 余白付与するか
    /// - Returns: クロップされたPDFPageオブジェクト
    func cropPage(of pdfPath: String,
                  page: Int,
                  from inputDocument: PDFDocument,
                  addMargin: Bool) -> PDFPage? {
        let index = page - 1
        guard let pdfPage = inputDocument.page(at: index) else { return nil }
        
        let leftMargin = addMargin ? CGFloat(self.leftMargin) : 0
        let rightMargin = addMargin ? CGFloat(self.rightMargin) : 0
        let topMargin = addMargin ? CGFloat(self.topMargin): 0
        let bottomMargin = addMargin ? CGFloat(self.bottomMargin) : 0
        
        guard let bbStr = keepPageSizeFlag
                ? PDFPageBox(filePath: pdfPath, page: page)?.bboxString(of: pageBoxType,
                                                                        hires: false,
                                                                        addHeader: true)
                : self.bboxString(ofPdf: pdfPath, page: page, hires: false) else { return nil }
        
        if bbStr == "" {
            return nil
        }

        let bboxComponents = bbStr.replacingOccurrences(of: "%%BoundingBox: ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        guard bboxComponents.count == 4 else { return nil }
        let bbox = bboxComponents.compactMap { Int($0).map(CGFloat.init) }
        guard bbox.count == bboxComponents.count else { return nil }
        let (bboxLx, bboxLy, bboxUx, bboxUy) = (bbox[0], bbox[1], bbox[2], bbox[3])
        
        guard let mediaBox = pdfPage.pageBox?.mediaBoxRect else { return nil }
        let (mboxLx, mboxLy, mboxUx, mboxUy) = (mediaBox.minX, mediaBox.minY, mediaBox.minX + mediaBox.width, mediaBox.minY + mediaBox.height)
        
        let rotation = pdfPage.rotation
        
        let w: CGFloat
        let h: CGFloat
        let lx: CGFloat
        let ly: CGFloat
        
        if rotation == 0 {
            w = bboxUx - bboxLx + leftMargin + rightMargin
            h = bboxUy - bboxLy + topMargin + bottomMargin
            lx = mboxLx + bboxLx - leftMargin
            ly = mboxLy + bboxLy - bottomMargin
        } else if rotation == 90 {
            w = bboxUy - bboxLy + topMargin + bottomMargin
            h = bboxUx - bboxLx + leftMargin + rightMargin
            lx = mboxUx - bboxUy - topMargin
            ly = mboxLy + bboxLx - leftMargin
        } else if rotation == 180 {
            w = bboxUx - bboxLx + leftMargin + rightMargin
            h = bboxUy - bboxLy + topMargin + bottomMargin
            lx = mboxUx - bboxUx - rightMargin
            ly = mboxUy - bboxUy - topMargin
        } else { // rotaton == 270
            w = bboxUy - bboxLy + topMargin + bottomMargin
            h = bboxUx - bboxLx + leftMargin + rightMargin
            lx = mboxLx + bboxLy - bottomMargin
            ly = mboxUy - bboxUx - rightMargin
        }
        
        guard w > 0, h > 0 else { // 消えてしまう場合は元と同じページを返す
            return pdfPage
        }
        
        let newMediaBox = NSRect(x: lx, y: ly, width: w, height: h)
        pdfPage.setBounds(newMediaBox, for: .mediaBox)
        pdfPage.setBounds(newMediaBox, for: .cropBox)
        
        return pdfPage
    }

    
    /// PDFの全ページ余白をクロップしたPDFを生成する
    /// - Parameters:
    ///   - inputPath: 入力PDFパス
    ///   - page: 特定のページ番号(1-index)，または0を指定した場合は全ページ対象
    ///   - outputPath: 出力PDFパス
    ///   - addMargin: 余白付与するか
    ///   - keepsText: 文字情報を保持するか（一部のページを取り出すとき，オブジェクトをそのまま写す）
    /// - Returns: 成功・失敗
    func generateCroppedPDF(of inputPath: String, page: Int, to outputPath: String, addMargin: Bool, keepsText: Bool) -> Bool {
        guard let inputDoc = PDFDocument(filePath: inputPath) else { return false }
        let totalPageCount = inputDoc.pageCount
        guard totalPageCount > 0 else { return false }
        let targetPages: [Int]
        if page == 0 {
            targetPages = Array(1...totalPageCount)
        } else {
            guard page > 0, page <= totalPageCount else { return false }
            targetPages = [page]
        }

        // ページ構成を変えない場合は元文書を保存する。新規文書へのinsertは
        // PDFKitの再描画を起こし、メッシュや描画状態の参照を壊すことがある。
        let preservesPageTree = targetPages.count == totalPageCount
        let sourceDocument = keepsText && !preservesPageTree ? CGPDFDocument(URL(fileURLWithPath: inputPath) as CFURL) : nil
        var copiedPages: [PDFPageCopier.Page] = []
        let outputDocument = preservesPageTree ? inputDoc : PDFDocument()
        for targetPage in targetPages {
            let originalPage = inputDoc.page(at: targetPage - 1)
            let originalBoxes = [PDFDisplayBox.mediaBox, .cropBox].map { originalPage?.bounds(for: $0) }
            guard let croppedPage = cropPage(of: inputPath,
                                             page: targetPage,
                                             from: inputDoc,
                                             addMargin: addMargin) else { return false }
            if let sourceDocument, let page = sourceDocument.page(at: targetPage) {
                let boxes = [PDFDisplayBox.mediaBox, .cropBox].map { croppedPage.bounds(for: $0) }
                copiedPages.append(.init(document: sourceDocument, page: page, box: boxes == originalBoxes ? nil : boxes[0]))
            }
            if !preservesPageTree {
                outputDocument.append(croppedPage)
            }
        }

        // 新規文書へのinsertはフォントも書き直し，検索・コピーの文字が原本と異なるものになる。
        // 写せないページは，PDFKitで書く。
        if sourceDocument != nil, copiedPages.count == targetPages.count, PDFPageCopier.write(copiedPages, to: outputPath) {
            return true
        }
        if sourceDocument != nil { showTextMayDiffer() }

        return outputDocument.writeToFilePath(outputPath)
    }

}

/// A bounding box with the margins added, or nil when a number does not fit in Int.
func enlargedBoundingBox(_ box: (Int, Int, Int, Int), left: Int, bottom: Int, right: Int, top: Int) -> (Int, Int, Int, Int)? {
    let (llx, o1) = box.0.subtractingReportingOverflow(left)
    let (lly, o2) = box.1.subtractingReportingOverflow(bottom)
    let (urx, o3) = box.2.addingReportingOverflow(right)
    let (ury, o4) = box.3.addingReportingOverflow(top)
    guard !(o1 || o2 || o3 || o4) else { return nil }
    return (llx, lly, urx, ury)
}


/// The result of scaling an EPS file.
enum EPSScaleResult: Equatable {
    case scaled(Data)
    /// The header comments, the bounding box or the %%EOF line are not as the scaling needs them.
    case unreadable
    /// The scaled bounding box does not fit in the integers of PostScript.
    case tooLarge
}

/// The EPS file scaled by a factor: its contents are wrapped in "save s s scale" … "restore", and its bounding boxes
/// are multiplied. Only the comment lines of DSC are read and changed; the rest is kept as bytes (eps2write writes
/// compressed data that is not text).
///
/// The header is read as the margins read it (bboxOf, isHeaderComment): the %! line, then the header comments. Its
/// lines must be ASCII and hold a %%BoundingBox that is not (atend). "save s s scale" goes after the line that ends the
/// header when that is %%EndComments, before it otherwise. The last line that is not blank must be %%EOF, and
/// "restore" goes before it.
/// - Parameters:
///   - scaleText: the factor as PostScript reads it (the same number as scale)
func scaledEPS(_ data: Data, by scale: Double, scaleText: String) -> EPSScaleResult {
    // The lines of the header, each with the index after its line break.
    var lineStart = data.startIndex
    var firstLine = true
    var boundingBox: Range<Data.Index>?
    var hiresBoundingBox: Range<Data.Index>?
    var saveIndex: Data.Index?
    let bbName = Array("%%BoundingBox:".utf8)
    let hiresName = Array("%%HiResBoundingBox:".utf8)

    func valueRange(of name: [UInt8], in line: Range<Data.Index>) -> Range<Data.Index> {
        var contentStart = line.lowerBound + name.count
        while contentStart < line.upperBound, data[contentStart] == 0x20 || data[contentStart] == 0x09 { contentStart += 1 }
        return contentStart..<line.upperBound
    }

    while lineStart < data.endIndex {
        let lineEnd = data[lineStart...].firstIndex { $0 == 0x0A || $0 == 0x0D } ?? data.endIndex
        var nextStart = lineEnd
        if nextStart < data.endIndex, data[nextStart] == 0x0D {
            nextStart += 1
            if nextStart < data.endIndex, data[nextStart] == 0x0A { nextStart += 1 }
        } else if nextStart < data.endIndex {
            nextStart += 1
        }
        let line = data[lineStart..<lineEnd]
        if firstLine {
            guard line.starts(with: Array("%!".utf8)) else { return .unreadable }
            firstLine = false
        } else if Converter.isHeaderComment(line) {
            if boundingBox == nil, line.starts(with: bbName) {
                boundingBox = valueRange(of: bbName, in: lineStart..<lineEnd)
            } else if hiresBoundingBox == nil, line.starts(with: hiresName) {
                hiresBoundingBox = valueRange(of: hiresName, in: lineStart..<lineEnd)
            }
        } else {
            // The line that ends the header.
            let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            if text == "%%EndComments" {
                guard lineEnd < data.endIndex else { return .unreadable }
                saveIndex = nextStart
            } else {
                saveIndex = lineStart
            }
            break
        }
        guard line.allSatisfy({ $0 < 0x80 }) else { return .unreadable }
        lineStart = nextStart
    }

    guard let saveIndex, let boundingBox else { return .unreadable }

    // The last line that is not blank: %%EOF.
    var end = data.endIndex
    while end > saveIndex, [0x20, 0x09, 0x0D, 0x0A].contains(data[end - 1]) { end -= 1 }
    var eofStart = end
    while eofStart > saveIndex, data[eofStart - 1] != 0x0A, data[eofStart - 1] != 0x0D { eofStart -= 1 }
    // saveIndex starts a line, so eofStart does (it stops at a line break or there).
    guard String(decoding: data[eofStart..<end], as: UTF8.self)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t")) == "%%EOF" else { return .unreadable }

    func numbers(_ range: Range<Data.Index>) -> [Double]? {
        let fields = String(decoding: data[range], as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\t" })
        let values = fields.compactMap { Double($0) }
        guard fields.count == 4, values.count == 4, values.allSatisfy(\.isFinite) else { return nil }
        return values
    }

    guard let box = numbers(boundingBox) else { return .unreadable }
    // In decimal, from the numbers as written: 100 times 1.1 is 110, not the 110.00000000000001 of binary.
    let boxFields = String(decoding: data[boundingBox], as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\t" })
    guard let decimalScale = Decimal(string: scaleText, locale: Locale(identifier: "en_US_POSIX")) else { return .tooLarge }
    var scaledBox: [Double] = []
    for (index, field) in boxFields.enumerated() {
        guard let value = Decimal(string: String(field), locale: Locale(identifier: "en_US_POSIX")) else { return .unreadable }
        var product = value * decimalScale
        var rounded = Decimal()
        NSDecimalRound(&rounded, &product, 0, index < 2 ? .down : .up)
        scaledBox.append(Double(truncating: rounded as NSNumber))
    }
    guard box.count == 4, scaledBox.count == 4,
          scaledBox.allSatisfy({ $0.isFinite && abs($0) <= Double(Int32.max) }) else { return .tooLarge }
    let boxText = scaledBox.map { String(Int($0)) }.joined(separator: " ")

    var hiresText: String?
    if let hiresBoundingBox {
        guard let hires = numbers(hiresBoundingBox) else { return .unreadable }
        let scaledHires = hires.map { $0 * scale }
        guard scaledHires.allSatisfy({ $0.isFinite && abs($0) <= Double(Int32.max) }) else { return .tooLarge }
        // A size made too small to write (0 for a number that is not) is an error.
        guard zip(hires, scaledHires).allSatisfy({ $0.0 == 0 || $0.1 != 0 }) else { return .tooLarge }
        // As Ghostscript writes it (six decimals), and a number under 0.001 with six significant digits.
        hiresText = scaledHires.map { $0 != 0 && abs($0) < 0.001 ? String(format: "%.6g", $0) : String(format: "%f", $0) }
            .joined(separator: " ")
    }

    // From the end, so that the earlier indexes still hold.
    var result = data
    result.insert(contentsOf: Data("restore\n".utf8), at: eofStart)
    result.insert(contentsOf: Data("save \(scaleText) \(scaleText) scale\n".utf8), at: saveIndex)
    var replacements = [(boundingBox, boxText)]
    if let hiresBoundingBox, let hiresText { replacements.append((hiresBoundingBox, hiresText)) }
    for (range, text) in replacements.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
        result.replaceSubrange(range, with: Data(text.utf8))
    }
    return .scaled(result)
}


/// The result of scaling an SVG file.
enum SVGScaleResult: Equatable {
    case scaled(String)
    /// The outer <svg> tag cannot be found, or its width or height is not a plain number.
    case unreadable
    /// A scaled width or height is not a finite number of single precision.
    case tooLarge
}

/// The range of the start tag of the outer <svg> element.
private func outerSVGTagRange(in svg: String) -> NSRange? {
    guard let regex = try? NSRegularExpression(pattern: "<svg\\b[^>]*>") else { return nil }
    return regex.firstMatch(in: svg, range: NSRange(location: 0, length: svg.nsLength))?.range
}

/// The width and height attributes of the outer <svg> element: the range of each value and the number in it. A
/// value that is not a plain number (a unit, a percentage) has no number.
private func outerSVGSizeAttributes(in svg: String) -> [(name: String, range: NSRange, value: Double?)]? {
    guard let tagRange = outerSVGTagRange(in: svg),
          let regex = try? NSRegularExpression(pattern: "\\s(width|height)\\s*=\\s*\"([^\"]*)\"") else { return nil }
    let number = try? NSRegularExpression(pattern: "^[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?$")
    return regex.matches(in: svg, range: tagRange).map { match in
        let text = svg.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let isNumber = number?.firstMatch(in: text, range: NSRange(location: 0, length: text.nsLength)) != nil
        return (svg.substring(with: match.range(at: 1)), match.range(at: 2), isNumber ? Double(text) : nil)
    }
}

/// The width and height of the outer <svg> element, when both are there and plain numbers.
func outerSVGSize(of svg: String) -> (width: Double, height: Double)? {
    guard let attributes = outerSVGSizeAttributes(in: svg),
          let width = attributes.first(where: { $0.name == "width" })?.value,
          let height = attributes.first(where: { $0.name == "height" })?.value else { return nil }
    return (width, height)
}

/// A number for an SVG file: decimal with at most six digits after the point; a number under 0.001 with six
/// significant digits, with an exponent when it needs one, so that it is not 0.
func svgNumberString(_ value: Double) -> String {
    if value != 0, abs(value) < 0.001 {
        return String(format: "%.6g", value)
    }
    var text = String(format: "%.6f", value)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text == "-0" ? "0" : text
}

/// The SVG file scaled by a factor: the numbers of the width and height of the outer <svg> element are multiplied,
/// with no unit as before; the viewBox is kept. A file without them (the display size removed) is kept as it is.
func scaledSVG(_ svg: String, by scale: Double) -> SVGScaleResult {
    guard let attributes = outerSVGSizeAttributes(in: svg) else { return .unreadable }
    var result = svg as NSString
    for attribute in attributes.sorted(by: { $0.range.location > $1.range.location }) {
        guard let value = attribute.value else { return .unreadable }
        let scaled = value * scale
        guard scaled.isFinite, abs(scaled) <= Double(Float.greatestFiniteMagnitude),
              value == 0 || abs(scaled) >= Double(Float.leastNormalMagnitude) else { return .tooLarge }
        result = result.replacingCharacters(in: attribute.range, with: svgNumberString(scaled)) as NSString
    }
    return .scaled(result as String)
}
