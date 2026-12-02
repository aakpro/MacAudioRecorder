import Foundation

public enum NotesRenderer {
    public static func markdown(
        header: NotesHeader,
        outcome: NotesOutcome,
        segments: [TranscriptSegment],
        markers: [MarkerItem]
    ) -> String {
        var md = "# Meeting Notes — \(header.recordingName)\n\n"
        if let recordedAt = header.recordedAt {
            md += "**Date**: \(RecordingNaming.displayDate(recordedAt))\n"
        }
        if let duration = header.duration, duration > 0 {
            let total = Int(duration)
            let mins = total / 60
            let secs = total % 60
            md += "**Duration**: \(mins)m \(secs)s\n"
        }
        if let languages = header.languages, !languages.isEmpty {
            md += "**Languages**: \(languages)\n"
        }
        if let engine = header.engine, !engine.isEmpty {
            md += "**Engine**: \(engine)\n"
        }
        if let coverage = header.coverage {
            md += "**Speech transcribed**: \(Int((coverage * 100.0).rounded()))%\n"
        }
        md += "\n---\n\n"

        switch outcome {
        case .notes(let notes):
            if !notes.summary.isEmpty {
                md += "## Summary\n\n"
                for bullet in notes.summary { md += "- \(bullet)\n" }
                md += "\n"
            }
            if !notes.decisions.isEmpty {
                md += "## Decisions\n\n"
                for bullet in notes.decisions { md += "- \(bullet)\n" }
                md += "\n"
            }
            if !notes.actionItems.isEmpty {
                md += "## Action items\n\n"
                for item in notes.actionItems {
                    var line = "- [ ] \(item.task)"
                    if let owner = item.owner, !owner.isEmpty {
                        line += " — \(owner)"
                    }
                    if let ts = item.timestamp {
                        line += " [\(NotesChunker.formatTimestamp(ts))]"
                    }
                    md += "\(line)\n"
                }
                md += "\n"
            }
            if !notes.openQuestions.isEmpty {
                md += "## Open questions\n\n"
                for bullet in notes.openQuestions { md += "- \(bullet)\n" }
                md += "\n"
            }
            if !notes.topics.isEmpty {
                md += "## Topics\n\n"
                for topic in notes.topics {
                    md += "- [\(NotesChunker.formatTimestamp(topic.timestamp))] \(topic.title)\n"
                }
                md += "\n"
            }
            if !markers.isEmpty {
                md += "## Markers\n\n"
                for m in markers {
                    md += "- **[\(m.formattedTimestamp)]** \(m.label)\n"
                }
                md += "\n"
            }
            if !notes.skippedRanges.isEmpty {
                let ranges = notes.skippedRanges.map {
                    "[\(NotesChunker.formatTimestamp($0.lowerBound))–\(NotesChunker.formatTimestamp($0.upperBound))]"
                }.joined(separator: ", ")
                md += "Not summarized: \(ranges)\n\n"
            }

        case .unavailable(let reason):
            md += "No AI summary: \(reason)\n\n"
            if !markers.isEmpty {
                md += "## Markers\n\n"
                for m in markers {
                    md += "- **[\(m.formattedTimestamp)]** \(m.label)\n"
                }
                md += "\n"
            }
        }

        let transcript = TranscriptFormatter.plainText(segments)
        md += "<details><summary>Full transcript</summary>\n\n"
        if !transcript.isEmpty {
            md += transcript
            if !transcript.hasSuffix("\n") { md += "\n" }
        }
        md += "</details>\n"

        return md
    }
}
