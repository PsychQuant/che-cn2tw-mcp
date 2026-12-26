import Foundation
import CheCn2TwMCPCore

do {
    let server = try await CheCn2TwMCPServer()
    await server.run()
} catch {
    FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
    exit(1)
}
