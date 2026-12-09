//  FileManager-Extension.swift --- Translated into Swift by Yusuke Terada on 03 Oct 2020
//  Original Work: NSFileManager-Extension.m --- Created by Matt Gallagher on 06 May 2010
//
//  This software is provided 'as-is', without any express or implied
//  warranty. In no event will the authors be held liable for any damages
//  arising from the use of this software. Permission is granted to anyone to
//  use this software for any purpose, including commercial applications, and to
//  alter it and redistribute it freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//     claim that you wrote the original software. If you use this software
//     in a product, an acknowledgment in the product documentation would be
//     appreciated but is not required.
//  2. Altered source versions must be plainly marked as such, and must not be
//     misrepresented as being the original software.
//  3. This notice may not be removed or altered from any source
//     distribution.
//

import Foundation

extension FileManager {
    func isDirectory(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileExists(atPath: path, isDirectory: &isDirectory) else { return false }
        return isDirectory.boolValue
    }

    func isRegularFile(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileExists(atPath: path, isDirectory: &isDirectory) else { return false }
        return !isDirectory.boolValue
    }

    func directoryStatus(atPath path: String) -> Bool? {
        var isDirectory: ObjCBool = false
        guard fileExists(atPath: path, isDirectory: &isDirectory) else { return nil }
        return isDirectory.boolValue
    }

    /// The temporary folder: $TMPDIR when it is a full path to a folder (Foundation's temporaryDirectory does not follow
    /// it; a relative one would change with the current directory, which the conversion changes), else the user's
    /// temporary folder of macOS.
    var userTemporaryDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["TMPDIR"], path.hasPrefix("/"), isDirectory(atPath: path) {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return temporaryDirectory
    }

    /// TeX2img works in a folder of its own in the temporary folder, $TMPDIR/<bundle identifier>, made when missing and
    /// kept to the user; the command-line tool, which has no bundle, shares the application's. The temporary folder
    /// itself when the folder cannot be made or used.
    var tex2imgTemporaryDirectory: URL {
        let parent = userTemporaryDirectory
        let folder = parent.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.loveinequality.TeX2img", isDirectory: true)
        do {
            try createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return parent
        }
        // One that was there already is used only when it is a folder of the user's itself (not a link to another one),
        // kept to the user, and files can be made in it.
        // Not one whose permissions cannot be set, such as an append-only folder, from which the work files could not be
        // deleted either.
        guard let attributes = try? attributesOfItem(atPath: folder.path), attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              (try? setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)) != nil,
              access(folder.path, W_OK | X_OK) == 0 else { return parent }
        return folder
    }

    var applicationSupportDirectory: String? {
        guard let executableName = Bundle.main.infoDictionary?["CFBundleExecutable"] as? String else { return nil }
        
        do {
            let result = try self.findOrCreateDirectory(searchPathDirectory: .applicationSupportDirectory,
                                                        inDomain: .userDomainMask,
                                                        appendPathComponent: executableName)
            return result
        } catch {
            print("Unable to find or create application support directory.")
            return nil
        }
    }
    
    func findOrCreateDirectory(searchPathDirectory: SearchPathDirectory,
                                        inDomain domainMask: SearchPathDomainMask,
                                        appendPathComponent appendComponent: String) throws -> String? {
        //
        // Search for the path
        //
        let paths = NSSearchPathForDirectoriesInDomains(searchPathDirectory, domainMask, true)
        
        //
        // Normally only need the first path returned
        // Append the extra path component
        //
        guard let resolvedPath = paths.first?.appendingPathComponent(appendComponent) else { return nil }
        
        //
        // Create the path if it doesn't exist
        //
        do {
            try self.createDirectory(atPath: resolvedPath,
                                     withIntermediateDirectories: true,
                                     attributes: nil)
        } catch {
            throw error
        }
        
        //
        // If we've made it this far, we have a success
        //
        return resolvedPath
    }
}
