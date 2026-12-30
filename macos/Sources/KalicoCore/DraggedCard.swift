import CoreTransferable
import UniformTypeIdentifiers

public struct DraggedCard: Codable, Equatable, Sendable, Transferable {
    public let id: Board.Card.ID

    public init(_ card: Board.Card) {
        id = card.id
    }

    public static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.jobengine.kalico.card"))
    }
}
