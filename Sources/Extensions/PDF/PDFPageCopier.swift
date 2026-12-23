import CryptoKit
import Quartz

/// Writes pages of PDF files into a new file with their objects as they are.
///
/// Quartz (inserting a page into another PDFDocument, removing pages, drawing into a PDF context) and Ghostscript's
/// pdfwrite write the fonts of a page anew, and the characters that can be searched and copied are then not those of
/// the page: Quartz numbers the glyphs of a Type 1 font again but keeps its ToUnicode map for the old numbers, and
/// drops the map of a CID font; Ghostscript leaves out the characters mapped to two code points. Here the fonts, and
/// everything else that a page uses, are copied object by object, as PDFKit does when it writes a document whose pages
/// are not changed. A background is drawn under the contents, and a scaled page draws the contents as a form.
final class PDFPageCopier {
    /// A page to write.
    struct Page {
        /// Kept here, because a CGPDFPage does not keep its document.
        let document: CGPDFDocument
        let page: CGPDFPage
        /// The visible part, in the coordinates of the page. nil keeps the boxes of the page.
        var box: CGRect?
        /// Drawn under the contents, over the whole MediaBox.
        var background: CGColor?
        var scaling: Scaling?
    }

    /// The part shown of a page made as large as a page of this size, at the origin, with /Rotate drawn in it.
    struct Scaling {
        let shownBox: CGRect
        /// The factor from the units of the page.
        let factor: CGFloat
        let width: CGFloat
        let height: CGFloat
    }

    /// What cannot be copied: the caller writes the page in another way.
    private struct Unsupported: Error {}

    /// An object that has a number and is not written yet.
    private enum Pending {
        case dictionary(Int, CGPDFDictionaryRef)
        case stream(Int, CGPDFStreamRef)
    }

    private var output = Data()
    /// The offset of each object, from number 1.
    private var offsets: [Int] = []
    /// The numbers of the objects already met, by their address: CoreGraphics gives the same one for each reference
    /// to an object, and keeps it as long as the document.
    private var numbers: [UInt: Int] = [:]
    private var pending: [Pending] = []
    /// The entries that replace those of a dictionary (nil: left out), by its address.
    private var replacements: [UInt: [String: Data?]] = [:]

    /// Whether all the pages of one document are written, in their size: the links between them are then kept.
    private var keepsAllPages = false
    /// Whether the structure (the tags) of the document is written, too. It is not for a part of the pages, because it
    /// holds what the others say, nor for contents that become a form.
    private var keepsStructure = false
    /// The widgets of forms that are written.
    private var fields: [Data] = []
    /// The entries written of arrays inside arrays, which are written again at each place that refers to them.
    private var nestedElements = 0

    /// The numbers of the dictionaries and streams written, by what they hold, when files are merged: the pages of one document, written
    /// into a file each before, have the same fonts and images.
    private var numbersByDigest: [Data: Int]?
    /// The digests of the dictionaries and streams, by their address. nil: not to be shared.
    private var digests: [UInt: Data?] = [:]
    private var digestedElements = 0

    private init() {}

    // MARK: - Writing files

    /// Writes the pages into a file. False when something in them cannot be copied or the file cannot be written; a
    /// file that is already there is then kept.
    static func write(_ pages: [Page], to path: String) -> Bool {
        guard !pages.isEmpty, let data = try? PDFPageCopier().file(of: pages) else { return false }
        // Read back before it is used.
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              document.numberOfPages == pages.count else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil
    }

    /// Draws a background under each page of a file, in place.
    static func fillBackground(of path: String, with color: NSColor) -> Bool {
        guard var pages = pages(of: path) else { return false }
        for index in pages.indices { pages[index].background = color.cgColor }
        return write(pages, to: path)
    }

    /// Writes the pages of the files into one file.
    static func merge(_ paths: [String], to path: String) -> Bool {
        var merged: [Page] = []
        for path in paths {
            guard let pages = pages(of: path) else { return false }
            merged += pages
        }
        return write(merged, to: path)
    }

    private static func pages(of path: String) -> [Page]? {
        guard let document = CGPDFDocument(URL(fileURLWithPath: path) as CFURL), document.numberOfPages > 0 else { return nil }
        let pages = (1...document.numberOfPages).compactMap { number in
            document.page(at: number).map { Page(document: document, page: $0) }
        }
        return pages.count == document.numberOfPages ? pages : nil
    }

    private func file(of pages: [Page]) throws -> Data {
        var documents: [CGPDFDocument] = []
        var version = (major: Int32(1), minor: Int32(5))
        for page in pages {
            let document = page.document
            if !documents.contains(where: { $0 === document }) { documents.append(document) }
            var major: Int32 = 1, minor: Int32 = 0
            document.getVersion(majorVersion: &major, minorVersion: &minor)
            if (major, minor) > version { version = (major, minor) }
        }

        if documents.count > 1 { numbersByDigest = [:] }
        keepsAllPages = documents.count == 1 && pages.count == documents[0].numberOfPages && pages.allSatisfy { $0.scaling == nil }
        keepsStructure = keepsAllPages && pages.allSatisfy { $0.background == nil || !isKnockout($0.page.dictionary) }

        output += "%PDF-\(version.major).\(version.minor)\n%\u{E2}\u{E3}\u{CF}\u{D3}\n".latin1
        let catalogNumber = newNumber()
        let pagesNumber = newNumber()
        // The pages have their numbers first, for the links to them. A page written twice is two pages.
        let pageNumbers = pages.map { page -> Int in
            let number = newNumber()
            if let dictionary = page.page.dictionary, numbers[address(dictionary)] == nil {
                numbers[address(dictionary)] = number
            }
            return number
        }

        for (page, number) in zip(pages, pageNumbers) {
            try writePage(page, number: number, parent: pagesNumber)
            try writePending()
        }
        var catalog = "<< /Type /Catalog /Pages \(pagesNumber) 0 R".latin1
        if let layers = try optionalContentProperties(of: documents) {
            catalog += " /OCProperties ".latin1 + layers
        }
        if keepsStructure, let root = documents[0].catalog {
            for key in ["StructTreeRoot", "MarkInfo", "Lang"] {
                if let object = object(key, in: root) { catalog += " /\(key) ".latin1 + (try value(object)) }
            }
        }
        if keepsAllPages, let root = documents[0].catalog {
            if let destinations = object("Dests", in: root) { catalog += " /Dests ".latin1 + (try value(destinations)) }
            if let names = object("Names", in: root).flatMap(dictionaryValue), let destinations = object("Dests", in: names) {
                catalog += " /Names << /Dests ".latin1 + (try value(destinations)) + " >>".latin1
            }
        }
        if !fields.isEmpty {
            // The appearance of the fields that have none is made of these.
            catalog += " /AcroForm << /Fields [".latin1 + fields.joined(separator: " ".latin1) + "]".latin1
            let forms = documents.compactMap { form(of: $0) }
            for key in ["DR", "DA", "NeedAppearances"] {
                if let object = forms.lazy.compactMap({ self.object(key, in: $0) }).first {
                    catalog += " /\(key) ".latin1 + (try value(object))
                }
            }
            catalog += " >>".latin1
        }
        writeObject(catalogNumber, catalog + " >>".latin1)
        writeObject(pagesNumber, ("<< /Type /Pages /Count \(pages.count) /Kids ["
                                  + pageNumbers.map { "\($0) 0 R" }.joined(separator: " ") + "] >>").latin1)
        var trailer = "/Root \(catalogNumber) 0 R".latin1
        if let info = documents.first?.info {
            trailer += " /Info ".latin1 + reference(toDictionary: info)
        }
        try writePending()

        let start = output.count
        var table = "xref\n0 \(offsets.count + 1)\n0000000000 65535 f \n"
        for offset in offsets {
            // Every number that was given has its object; the offsets have ten digits.
            guard offset > 0, offset < 10_000_000_000 else { throw Unsupported() }
            table += String(format: "%010ld 00000 n \n", offset)
        }
        output += (table + "trailer\n<< /Size \(offsets.count + 1) ").latin1 + trailer
        output += " >>\nstartxref\n\(start)\n%%EOF\n".latin1
        return output
    }

    // MARK: - Pages

    /// The entries of a page that are written as they are. The others are written otherwise (the boxes, the contents,
    /// …) or are not drawn: private data of applications, metadata, threads, …
    private static let pageEntriesCopied: Set<String> = ["Group", "Tabs", "BleedBox", "TrimBox", "ArtBox"]

    /// Whether the objects of a page knock out each other, and would knock out a background drawn with them.
    private func isKnockout(_ page: CGPDFDictionaryRef?) -> Bool {
        guard let group = page.flatMap({ object("Group", in: $0) }).flatMap(dictionaryValue) else { return false }
        var knockout: CGPDFBoolean = 0
        return CGPDFDictionaryGetBoolean(group, "K", &knockout) && knockout != 0
    }

    private func writePage(_ page: Page, number: Int, parent: Int) throws {
        guard let dictionary = page.page.dictionary else { throw Unsupported() }
        var body = "<< /Type /Page /Parent \(parent) 0 R".latin1
        let mediaBox: CGRect

        if let scaling = page.scaling {
            mediaBox = CGRect(x: 0, y: 0, width: scaling.width, height: scaling.height)
        } else {
            mediaBox = page.box ?? page.page.getBoxRect(.mediaBox)
            if page.box == nil, inherited("CropBox", of: dictionary) != nil {
                body += " /CropBox \(array(page.page.getBoxRect(.cropBox)))".latin1
            }
            if let rotation = inherited("Rotate", of: dictionary) { body += " /Rotate ".latin1 + (try value(rotation)) }
            if let unit = object("UserUnit", in: dictionary) { body += " /UserUnit ".latin1 + (try value(unit)) }
        }
        body += " /MediaBox \(array(mediaBox))".latin1

        // The other boxes are of the page before it was cropped or scaled.
        var leftOut: Set<String> = page.box == nil && page.scaling == nil ? [] : ["BleedBox", "TrimBox", "ArtBox"]
        // Contents that knock out each other are drawn as a group of their own.
        let group = isKnockout(dictionary) ? object("Group", in: dictionary).flatMap(dictionaryValue) : nil
        if group != nil { leftOut.insert("Group") }
        for (key, object) in entries(of: dictionary) where Self.pageEntriesCopied.contains(key) && !leftOut.contains(key) {
            body += " ".latin1 + name(key) + " ".latin1 + (try value(object))
        }

        if keepsStructure, let parents = object("StructParents", in: dictionary) {
            body += " /StructParents ".latin1 + (try value(parents))
        }

        var resources: CGPDFDictionaryRef?
        if let object = inherited("Resources", of: dictionary) {
            guard CGPDFObjectGetValue(object, .dictionary, &resources) else { throw Unsupported() }
        }
        var contents: [String] = []
        if let background = page.background {
            let fill = try backgroundContents(background, over: mediaBox, resources: group == nil ? resources : nil)
            contents.append("\(writeStream(fill.contents)) 0 R")
            if group == nil { body += " /Resources ".latin1 + fill.resources }
            if group != nil {
                let form = try writeForm(of: dictionary, box: mediaBox, resources: resources, group: group)
                contents.append("\(writeStream("q /Page Do Q\n".latin1)) 0 R")
                body += " /Resources ".latin1 + fill.resources.dropLast(2) + "/XObject << /Page \(form) 0 R >> >>".latin1
            }
        }

        if let scaling = page.scaling {
            guard page.background == nil else { throw Unsupported() }
            let matrix = self.matrix(of: scaling, rotation: page.page.rotationAngle)
            // Drawn as a form, so that the patterns, which are placed on the form, are scaled with the rest.
            let formNumber = try writeForm(of: dictionary, box: scaling.shownBox, resources: resources, group: group)
            let numbers = [matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty].map(number(_:)).joined(separator: " ")
            contents.append("\(writeStream("q \(numbers) cm /Page Do Q\n".latin1)) 0 R")
            body += " /Resources << /XObject << /Page \(formNumber) 0 R >> >>".latin1
            if let annotations = try scaledAnnotations(of: dictionary, in: page.page.document, matrix: matrix,
                                                          rotation: page.page.rotationAngle, factor: scaling.factor) {
                body += " /Annots ".latin1 + annotations
            }
        } else {
            if page.background == nil {
                body += " /Resources ".latin1 + (resources.map { reference(toDictionary: $0) } ?? "<< >>".latin1)
            }
            if page.background == nil, let group { body += " /Group ".latin1 + reference(toDictionary: group) }
            if page.background == nil || group == nil { contents += try contentStreams(of: dictionary).map { String(decoding: try reference(toStream: $0), as: UTF8.self) } }
            let annotations = annotations(of: dictionary)
            if !annotations.isEmpty {
                for annotation in annotations {
                    if let own = try fieldEntries(of: annotation, in: page.page.document) {
                        replacements[address(annotation)] = own
                        fields.append(reference(toDictionary: annotation))
                    }
                }
                body += " /Annots [".latin1 + annotations.map { reference(toDictionary: $0) }.joined(separator: " ".latin1) + "]".latin1
            }
        }
        body += " /Contents [\(contents.joined(separator: " "))] >>".latin1
        writeObject(number, body)
    }

    /// Writes the contents of a page as a form and returns its number.
    private func writeForm(of page: CGPDFDictionaryRef, box: CGRect, resources: CGPDFDictionaryRef?,
                           group: CGPDFDictionaryRef?) throws -> Int {
        var form = "/Type /XObject /Subtype /Form /BBox \(array(box))".latin1
        form += " /Resources ".latin1 + (resources.map { reference(toDictionary: $0) } ?? "<< >>".latin1)
        if let group {
            // The group of a page is always isolated. Written here: a form in the contents may have the same one.
            form += " /Group <<".latin1 + (try body(of: group, leavingOut: ["I"])) + " /I true >>".latin1
        }
        return writeStream(try joinedContents(of: page), entries: form)
    }

    private func form(of document: CGPDFDocument?) -> CGPDFDictionaryRef? {
        document?.catalog.flatMap { object("AcroForm", in: $0) }.flatMap(dictionaryValue)
    }

    /// The operators that a field is drawn with, with the size of the font (the number before Tf) scaled. 0 stays: the
    /// size is then that of the field.
    private func scaledAppearance(_ operators: [UInt8], by factor: CGFloat) -> [UInt8] {
        var words = operators.split(whereSeparator: { [0x00, 0x09, 0x0A, 0x0C, 0x0D, 0x20].contains($0) }).map(Array.init)
        for index in words.indices.dropFirst() where words[index] == Array("Tf".utf8) {
            guard let size = Double(String(decoding: words[index - 1], as: UTF8.self)) else { continue }
            words[index - 1] = Array(number(size * factor).utf8)
        }
        return Array(words.joined(separator: [0x20]))
    }

    /// The annotations of a page but the links to pages of the document when the output has other pages.
    private func annotations(of page: CGPDFDictionaryRef) -> [CGPDFDictionaryRef] {
        (object("Annots", in: page).map(elements(of:)) ?? []).compactMap(dictionaryValue).filter { annotation in
            guard !keepsAllPages, nameValue("Subtype", in: annotation) == "Link" else { return true }
            if object("Dest", in: annotation) != nil { return false }
            return object("A", in: annotation).flatMap(dictionaryValue).flatMap { nameValue("S", in: $0) } != "GoTo"
        }
    }

    /// The entries that make a widget of a form a field of its own: the fields above it, which hold the widgets of the
    /// other pages, are not copied, and what it takes from them (its type, its value, …) is written in it. nil for
    /// another annotation.
    private func fieldEntries(of annotation: CGPDFDictionaryRef, in document: CGPDFDocument?,
                              factor: CGFloat = 1) throws -> [String: Data?]? {
        guard nameValue("Subtype", in: annotation) == "Widget" else { return nil }
        var own: [String: Data?] = [:]
        own.updateValue(nil, forKey: "Parent")
        for key in ["FT", "Ff", "V", "DV", "DA", "Q", "MaxLen", "Opt", "T", "TU"] where object(key, in: annotation) == nil {
            if let object = inherited(key, of: annotation) { own[key] = try value(object) }
        }
        if factor != 1, let object = inherited("DA", of: annotation) ?? form(of: document).flatMap({ object("DA", in: $0) }) {
            var string: CGPDFStringRef?
            if CGPDFObjectGetValue(object, .string, &string), let string {
                own["DA"] = self.string(scaledAppearance(Self.bytes(of: string), by: factor))
            }
        }
        return own
    }

    private func contentStreams(of page: CGPDFDictionaryRef) throws -> [CGPDFStreamRef] {
        guard let contents = object("Contents", in: page) else { return [] }
        let objects = CGPDFObjectGetType(contents) == .array ? elements(of: contents) : [contents]
        return try objects.compactMap { object in
            if CGPDFObjectGetType(object) == .null { return nil }
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream else { throw Unsupported() }
            return stream
        }
    }

    private func joinedContents(of page: CGPDFDictionaryRef) throws -> Data {
        var joined = Data()
        for stream in try contentStreams(of: page) {
            var format = CGPDFDataFormat.raw
            // Data in another file.
            if let dictionary = CGPDFStreamGetDictionary(stream), object("F", in: dictionary) != nil { throw Unsupported() }
            guard let data = CGPDFStreamCopyData(stream, &format) as Data?, format == .raw else { throw Unsupported() }
            joined += data
            joined += "\n".latin1
        }
        return joined
    }

    /// The contents that fill the box with a color, in the color space it has, and the resources of the page with
    /// those that they use.
    private func backgroundContents(_ color: CGColor, over box: CGRect,
                                    resources: CGPDFDictionaryRef?) throws -> (contents: Data, resources: Data) {
        var color = color
        if color.pattern != nil || color.colorSpace?.copyICCData() == nil {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let converted = color.converted(to: space, intent: .defaultIntent, options: nil) else { throw Unsupported() }
            color = converted
        }
        guard let space = color.colorSpace, let profile = space.copyICCData() as Data?,
              let components = color.components, components.count == space.numberOfComponents + 1,
              let alternate = [1: "DeviceGray", 3: "DeviceRGB", 4: "DeviceCMYK"][space.numberOfComponents] else { throw Unsupported() }

        let profileNumber = writeStream(profile, entries: "/N \(space.numberOfComponents) /Alternate /\(alternate)".latin1)
        var added = ["ColorSpace": "[/ICCBased \(profileNumber) 0 R]"]
        if color.alpha < 1 { added["ExtGState"] = "<< /ca \(number(color.alpha)) >>" }

        var written = "<<".latin1
        var names: [String: String] = [:]
        for (key, object) in resources.map(entries(of:)) ?? [] where added[key] == nil {
            written += " ".latin1 + name(key) + " ".latin1 + (try value(object))
        }
        for (key, entry) in added.sorted(by: { $0.key < $1.key }) {
            var category: CGPDFDictionaryRef?
            if let resources, let object = object(key, in: resources) {
                guard CGPDFObjectGetValue(object, .dictionary, &category) else { throw Unsupported() }
            }
            let existing = category.map(entries(of:)) ?? []
            var newName = "Background"
            while existing.contains(where: { $0.key == newName }) { newName += "_" }
            names[key] = newName
            written += " /\(key) <<".latin1
            for (key, object) in existing { written += " ".latin1 + name(key) + " ".latin1 + (try value(object)) }
            written += " /\(newName) \(entry) >>".latin1
        }
        written += " >>".latin1

        var contents = "q "
        if let state = names["ExtGState"] { contents += "/\(state) gs " }
        contents += "/\(names["ColorSpace"] ?? "") cs \(components.dropLast().map(number(_:)).joined(separator: " ")) sc "
        // A little larger than the page, so that its edges are filled.
        let area = box.standardized.insetBy(dx: -1, dy: -1)
        contents += [area.minX, area.minY, area.width, area.height].map(number(_:)).joined(separator: " ") + " re f Q\n"
        return (contents.latin1, written)
    }

    /// The matrix from the coordinates of the page to those of the scaled one.
    private func matrix(of scaling: Scaling, rotation: Int32) -> CGAffineTransform {
        let box = scaling.shownBox
        let k = scaling.factor
        switch ((rotation % 360) + 360) % 360 {
        case 90:
            return CGAffineTransform(a: 0, b: -k, c: k, d: 0, tx: -k * box.minY, ty: k * box.maxX)
        case 180:
            return CGAffineTransform(a: -k, b: 0, c: 0, d: -k, tx: k * box.maxX, ty: k * box.maxY)
        case 270:
            return CGAffineTransform(a: 0, b: k, c: -k, d: 0, tx: k * box.maxY, ty: -k * box.minX)
        default:
            return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: -k * box.minX, ty: -k * box.minY)
        }
    }

    /// The annotations of a page moved with its contents.
    private func scaledAnnotations(of page: CGPDFDictionaryRef, in document: CGPDFDocument?, matrix: CGAffineTransform,
                                   rotation: Int32, factor: CGFloat) throws -> Data? {
        let annotations = annotations(of: page)
        guard !annotations.isEmpty else { return nil }

        for annotation in annotations {
            var changed: [String: Data?] = [:]
            // NoRotate: upright on a turned page.
            var flags: CGPDFInteger = 0
            let staysUpright = CGPDFDictionaryGetInteger(annotation, "F", &flags) && flags & 16 != 0
            if let own = try fieldEntries(of: annotation, in: document, factor: factor) {
                changed = own
                fields.append(reference(toDictionary: annotation))
                if rotation % 360 != 0, !staysUpright {
                    // The direction of the text of a field that has no appearance, counterclockwise.
                    let characteristics = self.object("MK", in: annotation).flatMap(dictionaryValue)
                    var angle: CGPDFInteger = 0
                    if let characteristics { _ = CGPDFDictionaryGetInteger(characteristics, "R", &angle) }
                    angle = ((angle - CGPDFInteger(rotation)) % 360 + 360) % 360
                    changed["MK"] = "<<".latin1 + (try characteristics.map { try body(of: $0, leavingOut: ["R"]) } ?? Data())
                        + " /R \(angle) >>".latin1
                }
            }
            // The width of the border, which is drawn with the annotations that have no appearance.
            if let border = self.object("BS", in: annotation).flatMap(dictionaryValue) {
                var width: CGPDFReal = 1
                _ = CGPDFDictionaryGetNumber(border, "W", &width)
                changed["BS"] = "<<".latin1 + (try body(of: border, leavingOut: ["W"])) + " /W \(number(width * factor)) >>".latin1
            } else if let border = self.object("Border", in: annotation).map(elements(of:)), border.count >= 3 {
                let values = try border.map { element -> Data in
                    var length: CGPDFReal = 0
                    return CGPDFObjectGetValue(element, .real, &length) ? number(length * factor).latin1 : try value(element)
                }
                changed["Border"] = "[".latin1 + values.joined(separator: " ".latin1) + "]".latin1
            }
            var rect = CGRect.zero
            if let corners = self.object("Rect", in: annotation).flatMap(numbersValue), corners.count == 4 {
                rect = CGRect(x: corners[0], y: corners[1], width: corners[2] - corners[0], height: corners[3] - corners[1])
                rect = rect.standardized
                changed["Rect"] = array(rect.applying(matrix)).latin1
            }
            if matrix.a <= 0, staysUpright {
                // The upper left corner is in place.
                let corner = CGPoint(x: rect.minX, y: rect.maxY).applying(matrix)
                changed["Rect"] = array(CGRect(x: corner.x, y: corner.y - rect.height * factor,
                                               width: rect.width * factor, height: rect.height * factor)).latin1
            }
            for key in ["QuadPoints", "Vertices", "L", "CL"] {
                guard let points = self.object(key, in: annotation).flatMap(numbersValue) else { continue }
                changed[key] = array(points, movedBy: matrix).latin1
            }
            if let ink = self.object("InkList", in: annotation) {
                let strokes = elements(of: ink).compactMap(numbersValue).map { array($0, movedBy: matrix) }
                changed["InkList"] = "[\(strokes.joined(separator: " "))]".latin1
            }
            // The distances from the sides of the Rect, which are other sides on a turned page.
            changed.updateValue(nil, forKey: "RD")
            if matrix.a > 0, let distances = self.object("RD", in: annotation).flatMap(numbersValue) {
                changed["RD"] = "[\(distances.map { number($0 * factor) }.joined(separator: " "))]".latin1
            }
            defer { replacements[address(annotation)] = changed }

            // An appearance is fitted into the Rect: only its direction is changed.
            guard matrix.a <= 0, !staysUpright, let appearances = self.object("AP", in: annotation).flatMap(dictionaryValue) else { continue }
            let turn = CGAffineTransform(a: matrix.a / factor, b: matrix.b / factor, c: matrix.c / factor, d: matrix.d / factor,
                                         tx: 0, ty: 0)
            var written = "<<".latin1
            for (key, appearance) in entries(of: appearances) {
                written += " ".latin1 + name(key) + " ".latin1
                if let states = dictionaryValue(appearance) {
                    written += "<<".latin1
                    for (state, object) in entries(of: states) {
                        written += " ".latin1 + name(state) + " ".latin1 + (try turnedAppearance(object, by: turn))
                    }
                    written += " >>".latin1
                } else {
                    written += try turnedAppearance(appearance, by: turn)
                }
            }
            changed["AP"] = written + " >>".latin1
        }
        return "[".latin1 + annotations.map { reference(toDictionary: $0) }.joined(separator: " ".latin1) + "]".latin1
    }

    /// A form that draws an appearance turned. The appearance itself may be drawn elsewhere, too, and is not changed.
    private func turnedAppearance(_ appearance: CGPDFObjectRef, by turn: CGAffineTransform) throws -> Data {
        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(appearance, .stream, &stream), let stream,
              let dictionary = CGPDFStreamGetDictionary(stream),
              let corners = object("BBox", in: dictionary).flatMap(numbersValue), corners.count == 4 else {
            return try value(appearance)
        }
        var own = CGAffineTransform.identity
        if let m = object("Matrix", in: dictionary).flatMap(numbersValue), m.count == 6 {
            own = CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5])
        }
        let box = CGRect(x: corners[0], y: corners[1], width: corners[2] - corners[0], height: corners[3] - corners[1])
            .standardized.applying(own)
        let values = [turn.a, turn.b, turn.c, turn.d, 0, 0].map(number(_:)).joined(separator: " ")
        var form = "/Type /XObject /Subtype /Form /BBox \(array(box)) /Matrix [\(values)]".latin1
        form += " /Resources << /XObject << /Appearance ".latin1 + (try reference(toStream: stream)) + " >> >>".latin1
        return "\(writeStream("/Appearance Do\n".latin1, entries: form)) 0 R".latin1
    }

    // MARK: - Layers

    /// The layers (optional content) of the documents, without which those that are off would be shown.
    private func optionalContentProperties(of documents: [CGPDFDocument]) throws -> Data? {
        let properties = documents.compactMap { document in
            document.catalog.flatMap { object("OCProperties", in: $0) }.flatMap(dictionaryValue)
        }
        guard !properties.isEmpty else { return nil }
        if properties.count == 1 { return reference(toDictionary: properties[0]) }

        // The files merged: all the layers, each on or off as in its file.
        var layers: [Data] = []
        var hidden: [Data] = []
        var lists: [String: Data] = [:]
        for property in properties {
            let all = object("OCGs", in: property).map(elements(of:))?.compactMap(dictionaryValue) ?? []
            layers += all.map { reference(toDictionary: $0) }
            guard let defaults = object("D", in: property).flatMap(dictionaryValue) else { continue }
            for key in ["AS", "Order", "RBGroups", "Locked"] {
                for element in object(key, in: defaults).map(elements(of:)) ?? [] {
                    lists[key, default: Data()] += " ".latin1 + (try value(element))
                }
            }
            let off = object("OFF", in: defaults).map(elements(of:))?.compactMap(dictionaryValue) ?? []
            hidden += off.map { reference(toDictionary: $0) }
            if nameValue("BaseState", in: defaults) == "OFF" {
                let on = Set((object("ON", in: defaults).map(elements(of:))?.compactMap(dictionaryValue) ?? []).map { address($0) })
                hidden += all.filter { !on.contains(address($0)) }.map { reference(toDictionary: $0) }
            }
        }
        return "<< /OCGs [".latin1 + layers.joined(separator: " ".latin1)
            + "] /D << /OFF [".latin1 + hidden.joined(separator: " ".latin1) + "]".latin1
            + lists.sorted { $0.key < $1.key }.map { " /\($0.key) [".latin1 + $0.value + "]".latin1 }.joined(separator: Data())
            + " >> >>".latin1
    }

    // MARK: - Reading objects

    private func address<T>(_ reference: T) -> UInt { unsafeBitCast(reference, to: UInt.self) }

    /// The entries of a dictionary, in the order of their keys. The bytes of a key are the characters of Latin-1.
    private func entries(of dictionary: CGPDFDictionaryRef) -> [(key: String, object: CGPDFObjectRef)] {
        var entries: [(key: String, object: CGPDFObjectRef)] = []
        CGPDFDictionaryApplyBlock(dictionary, { key, object, _ in
            entries.append((String(latin1: key), object))
            return true
        }, nil)
        return entries.sorted { $0.key < $1.key }
    }

    private func object(_ key: String, in dictionary: CGPDFDictionaryRef) -> CGPDFObjectRef? {
        var object: CGPDFObjectRef?
        guard CGPDFDictionaryGetObject(dictionary, key, &object), let object, CGPDFObjectGetType(object) != .null else { return nil }
        return object
    }

    /// An entry of a page or of a field, or of the nodes above it.
    private func inherited(_ key: String, of page: CGPDFDictionaryRef) -> CGPDFObjectRef? {
        var node: CGPDFDictionaryRef? = page
        var depth = 0
        while let dictionary = node, depth < 100 {
            if let object = object(key, in: dictionary) { return object }
            node = object("Parent", in: dictionary).flatMap(dictionaryValue)
            depth += 1
        }
        return nil
    }

    private func elements(of object: CGPDFObjectRef) -> [CGPDFObjectRef] {
        var array: CGPDFArrayRef?
        guard CGPDFObjectGetValue(object, .array, &array), let array else { return [] }
        return (0..<CGPDFArrayGetCount(array)).compactMap { index in
            var element: CGPDFObjectRef?
            return CGPDFArrayGetObject(array, index, &element) ? element : nil
        }
    }

    private func dictionaryValue(_ object: CGPDFObjectRef) -> CGPDFDictionaryRef? {
        var dictionary: CGPDFDictionaryRef?
        return CGPDFObjectGetValue(object, .dictionary, &dictionary) ? dictionary : nil
    }

    private func numbersValue(_ object: CGPDFObjectRef) -> [CGFloat]? {
        guard CGPDFObjectGetType(object) == .array else { return nil }
        let numbers = elements(of: object).compactMap { element -> CGFloat? in
            var number: CGPDFReal = 0
            return CGPDFObjectGetValue(element, .real, &number) ? number : nil
        }
        return numbers.isEmpty ? nil : numbers
    }

    private func nameValue(_ key: String, in dictionary: CGPDFDictionaryRef) -> String? {
        var name: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, key, &name), let name else { return nil }
        return String(latin1: name)
    }

    // MARK: - Writing objects

    private func newNumber() -> Int {
        offsets.append(0)
        return offsets.count
    }

    private func writeObject(_ number: Int, _ body: Data) {
        offsets[number - 1] = output.count
        output += "\(number) 0 obj\n".latin1
        output += body
        output += "\nendobj\n".latin1
    }

    /// Writes a new stream and returns its number.
    private func writeStream(_ data: Data, entries: Data = Data()) -> Int {
        let number = newNumber()
        writeObject(number, streamBody(data, entries: entries, filter: nil))
        return number
    }

    /// The body of a stream: the data as they are with their filter, or compressed.
    private func streamBody(_ data: Data, entries: Data, filter: Data?) -> Data {
        var data = data
        var filter = filter ?? Data()
        if filter.isEmpty, let compressed = Self.deflated(data), compressed.count < data.count {
            data = compressed
            filter = "/Filter /FlateDecode".latin1
        }
        return "<< ".latin1 + entries + " ".latin1 + filter + " /Length \(data.count) >>\nstream\n".latin1
            + data + "\nendstream".latin1
    }

    /// The data in the zlib format, which FlateDecode reads. Foundation writes it without its header and checksum.
    private static func deflated(_ data: Data) -> Data? {
        guard !data.isEmpty, let compressed = try? (data as NSData).compressed(using: .zlib) as Data else { return nil }
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var index = 0
            while index < bytes.count {
                // As many bytes as cannot overflow 32 bits.
                let end = min(index + 5552, bytes.count)
                while index < end {
                    a &+= UInt32(bytes[index])
                    b &+= a
                    index += 1
                }
                a %= 65521
                b %= 65521
            }
        }
        let checksum = (b << 16) | a
        return Data([0x78, 0x9C]) + compressed + Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: checksum >> $0) })
    }

    private func writePending() throws {
        while let next = pending.popLast() {
            switch next {
            case .dictionary(let number, let dictionary):
                writeObject(number, "<<".latin1 + (try body(of: dictionary)) + " >>".latin1)
            case .stream(let number, let stream):
                try writeStream(stream, number: number)
            }
        }
    }

    private func writeStream(_ stream: CGPDFStreamRef, number: Int) throws {
        guard let dictionary = CGPDFStreamGetDictionary(stream) else { throw Unsupported() }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data? else { throw Unsupported() }
        // CoreGraphics decodes every filter but those of JPEG images, the last ones.
        var filter: Data?
        switch format {
        case .raw:
            break
        case .jpegEncoded, .JPEG2000:
            filter = "/Filter /\(format == .JPEG2000 ? "JPXDecode" : "DCTDecode")".latin1
            if let parameters = object("DecodeParms", in: dictionary) {
                let last = CGPDFObjectGetType(parameters) == .array ? elements(of: parameters).last : parameters
                if let last, dictionaryValue(last) != nil { filter? += " /DecodeParms ".latin1 + (try value(last)) }
            }
        @unknown default:
            throw Unsupported()
        }
        // The data may be in another file (F): the entries that say so are written as they are.
        let entries = try body(of: dictionary, leavingOut: ["Length", "Filter", "DecodeParms", "DL"])
        writeObject(number, streamBody(data, entries: entries, filter: filter))
    }

    private func body(of dictionary: CGPDFDictionaryRef, leavingOut leftOut: Set<String> = []) throws -> Data {
        let replaced = replacements[address(dictionary)] ?? [:]
        var body = Data()
        for (key, object) in entries(of: dictionary) where !leftOut.contains(key) && replaced[key] == nil {
            // The number in a structure that is not written. (A font or an image may have this name in the resources.)
            if !keepsStructure, key == "StructParent" || key == "StructParents", CGPDFObjectGetType(object) == .integer { continue }
            body += " ".latin1 + name(key) + " ".latin1 + (try value(object))
        }
        for (key, value) in replaced.sorted(by: { $0.key < $1.key }) {
            if let value { body += " ".latin1 + name(key) + " ".latin1 + value }
        }
        return body
    }

    private func reference(toDictionary dictionary: CGPDFDictionaryRef) -> Data {
        if let number = numbers[address(dictionary)] { return "\(number) 0 R".latin1 }
        // A page that is not written, for a link to it, and what holds all the pages.
        if let type = nameValue("Type", in: dictionary), ["Page", "Pages", "Catalog"].contains(type) { return "null".latin1 }
        let digest = numbersByDigest == nil ? nil : self.digest(of: dictionary, depth: 0)
        if let digest, let number = numbersByDigest?[digest] {
            numbers[address(dictionary)] = number
            return "\(number) 0 R".latin1
        }
        let number = newNumber()
        numbers[address(dictionary)] = number
        if let digest { numbersByDigest?[digest] = number }
        pending.append(.dictionary(number, dictionary))
        return "\(number) 0 R".latin1
    }

    private func reference(toStream stream: CGPDFStreamRef) throws -> Data {
        if let number = numbers[address(stream)] { return "\(number) 0 R".latin1 }
        let digest = numbersByDigest == nil ? nil : self.digest(of: stream, depth: 0)
        if let digest, let number = numbersByDigest?[digest] {
            numbers[address(stream)] = number
            return "\(number) 0 R".latin1
        }
        let number = newNumber()
        numbers[address(stream)] = number
        if let digest { numbersByDigest?[digest] = number }
        pending.append(.stream(number, stream))
        return "\(number) 0 R".latin1
    }

    // MARK: - Digests

    /// The digest of a stream with all that it refers to. nil when it leads back to itself or to something that is not
    /// shared: a layer or an annotation, which is the one of its page, or a dictionary that is written otherwise.
    private func digest(of stream: CGPDFStreamRef, depth: Int) -> Data? {
        if let digest = digests[address(stream)] { return digest }
        digests.updateValue(nil, forKey: address(stream))
        var format = CGPDFDataFormat.raw
        guard let dictionary = CGPDFStreamGetDictionary(stream), object("F", in: dictionary) == nil,
              let entries = digest(of: dictionary, depth: depth + 1),
              let data = CGPDFStreamCopyData(stream, &format) as Data? else { return nil }
        let digest = Data(SHA256.hash(data: "stream \(format.rawValue) ".latin1 + entries + data))
        digests[address(stream)] = digest
        return digest
    }

    private func digest(of dictionary: CGPDFDictionaryRef, depth: Int) -> Data? {
        if let digest = digests[address(dictionary)] { return digest }
        digests.updateValue(nil, forKey: address(dictionary))
        guard depth < 100, replacements[address(dictionary)] == nil, object("Rect", in: dictionary) == nil,
              !["OCG", "OCMD", "Page", "Pages", "Catalog"].contains(nameValue("Type", in: dictionary) ?? "") else { return nil }
        var hash = SHA256()
        for (key, object) in entries(of: dictionary) {
            guard let digest = digest(of: object, depth: depth + 1) else { return nil }
            hash.update(data: name(key) + " ".latin1 + digest)
        }
        let digest = "<<".latin1 + Data(hash.finalize())
        digests[address(dictionary)] = digest
        return digest
    }

    private func digest(of object: CGPDFObjectRef, depth: Int) -> Data? {
        switch CGPDFObjectGetType(object) {
        case .dictionary:
            return dictionaryValue(object).flatMap { digest(of: $0, depth: depth) }
        case .stream:
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream else { return nil }
            return digest(of: stream, depth: depth)
        case .array:
            let elements = elements(of: object)
            digestedElements += elements.count
            guard depth < 100, digestedElements < 2_000_000 else { return nil }
            var hash = SHA256()
            for element in elements {
                guard let digest = digest(of: element, depth: depth + 1) else { return nil }
                hash.update(data: digest + " ".latin1)
            }
            return "[".latin1 + Data(hash.finalize())
        default:
            return try? value(object)
        }
    }

    private func value(_ object: CGPDFObjectRef, depth: Int = 0) throws -> Data {
        switch CGPDFObjectGetType(object) {
        case .null:
            return "null".latin1
        case .boolean:
            var boolean: CGPDFBoolean = 0
            guard CGPDFObjectGetValue(object, .boolean, &boolean) else { throw Unsupported() }
            return (boolean != 0 ? "true" : "false").latin1
        case .integer:
            var integer: CGPDFInteger = 0
            guard CGPDFObjectGetValue(object, .integer, &integer) else { throw Unsupported() }
            return "\(integer)".latin1
        case .real:
            var real: CGPDFReal = 0
            guard CGPDFObjectGetValue(object, .real, &real), real.isFinite else { throw Unsupported() }
            return number(real).latin1
        case .name:
            var characters: UnsafePointer<CChar>?
            guard CGPDFObjectGetValue(object, .name, &characters), let characters else { throw Unsupported() }
            return name(String(latin1: characters))
        case .string:
            var string: CGPDFStringRef?
            guard CGPDFObjectGetValue(object, .string, &string), let string else { throw Unsupported() }
            return self.string(Self.bytes(of: string))
        case .array:
            // Only arrays inside arrays go deeper: a dictionary is written on its own.
            guard depth < 100 else { throw Unsupported() }
            if depth > 0 {
                nestedElements += elements(of: object).count
                guard nestedElements < 2_000_000 else { throw Unsupported() }
            }
            return "[".latin1 + (try elements(of: object).map { try value($0, depth: depth + 1) }).joined(separator: " ".latin1) + "]".latin1
        case .dictionary:
            guard let dictionary = dictionaryValue(object) else { throw Unsupported() }
            return reference(toDictionary: dictionary)
        case .stream:
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream else { throw Unsupported() }
            return try reference(toStream: stream)
        @unknown default:
            throw Unsupported()
        }
    }

    private static func bytes(of string: CGPDFStringRef) -> [UInt8] {
        Array(UnsafeBufferPointer(start: CGPDFStringGetBytePtr(string), count: CGPDFStringGetLength(string)))
    }

    private func string(_ bytes: [UInt8]) -> Data {
        var written = "(".latin1
        for byte in bytes {
            switch byte {
            case 0x28, 0x29, 0x5C: written += [0x5C, byte] // ( ) \
            case 0x0D: written += "\\r".latin1 // read as a line feed otherwise
            default: written.append(byte)
            }
        }
        return written + ")".latin1
    }

    private func name(_ characters: String) -> Data {
        var written = "/"
        for scalar in characters.unicodeScalars {
            if scalar.value > 0x20, scalar.value < 0x7F, !"#/()<>[]{}%".unicodeScalars.contains(scalar) {
                written.unicodeScalars.append(scalar)
            } else {
                written += String(format: "#%02X", scalar.value)
            }
        }
        return written.latin1
    }

    /// A number in decimal: PDF has no exponents.
    private func number(_ value: CGFloat) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        let shortest = "\(Double(value))"
        guard shortest.contains("e") else { return shortest }
        var text = String(format: "%.20f", Double(value))
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private func array(_ rect: CGRect) -> String {
        "[" + [rect.minX, rect.minY, rect.maxX, rect.maxY].map(number(_:)).joined(separator: " ") + "]"
    }

    private func array(_ coordinates: [CGFloat], movedBy matrix: CGAffineTransform) -> String {
        let moved = stride(from: 0, to: coordinates.count - 1, by: 2).flatMap { index -> [CGFloat] in
            let point = CGPoint(x: coordinates[index], y: coordinates[index + 1]).applying(matrix)
            return [point.x, point.y]
        }
        return "[" + moved.map(number(_:)).joined(separator: " ") + "]"
    }
}

private extension String {
    /// The characters of a C string, a byte each.
    init(latin1 characters: UnsafePointer<CChar>) {
        self = String(String.UnicodeScalarView(UnsafeBufferPointer(start: characters, count: strlen(characters)).map {
            Unicode.Scalar(UInt8(bitPattern: $0))
        }))
    }

    /// A byte for each character: everything written here is within Latin-1.
    var latin1: Data { Data(unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }) }
}

private extension Array where Element == Data {
    func joined(separator: Data) -> Data {
        var joined = Data()
        for (index, element) in enumerated() {
            if index > 0 { joined += separator }
            joined += element
        }
        return joined
    }
}
