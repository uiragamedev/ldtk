package electron;

/** Command line stand-in: no system clipboard, and no "electron" module to load. **/
class Clipboard {
	public static function readText() : String return null;
	public static function writeText(v:String) {}
}
