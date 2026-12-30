package job

type ReplyKind string

const (
	ReplyInterview ReplyKind = "interview"
	ReplyOffer     ReplyKind = "offer"
	ReplyRejection ReplyKind = "rejection"
	ReplyOther     ReplyKind = "other"
)
