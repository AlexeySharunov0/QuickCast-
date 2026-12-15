import Foundation

/// Errors raised by the local processing engines.
public enum ProcessingError: LocalizedError {
    case noInput
    case unsupported(String)
    case failed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .noInput: return "No input files provided."
        case .unsupported(let message): return "Unsupported: \(message)"
        case .failed(let message): return message
        case .cancelled: return "Operation cancelled."
        }
    }
}
