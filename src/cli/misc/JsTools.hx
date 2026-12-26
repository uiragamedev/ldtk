package misc;

/** Command line stand-in: only what the "data" package needs. **/
class JsTools {
	/** The CLI script lives in "extraFiles/cli", next to "extraFiles/embedAtlas" **/
	public static function getAssetsDir() : String {
		return js.node.Path.resolve(js.Node.__dirname, "..");
	}
}
