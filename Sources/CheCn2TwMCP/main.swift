import Foundation
import CheCn2TwMCPCore

do {
    let server = try await CheCn2TwMCPServer()
    try await server.run()
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
