/// Versioned resources published with a matching browser host. The host owns
/// the URLs and integrity digests; a different theme keeps its inline assets.
public struct DocumentResources: Sendable {
    public let themeID: String
    public let stylesheetPath: String
    public let stylesheetIntegrity: String
    public let scriptPath: String
    public let scriptIntegrity: String

    public init(themeID: String, stylesheetPath: String, stylesheetIntegrity: String,
                scriptPath: String, scriptIntegrity: String) {
        self.themeID = themeID
        self.stylesheetPath = stylesheetPath
        self.stylesheetIntegrity = stylesheetIntegrity
        self.scriptPath = scriptPath
        self.scriptIntegrity = scriptIntegrity
    }
}
