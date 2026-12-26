/** Command line stand-in for the editor App: only what the "data" package needs. **/
class App {
	public static var LOG : dn.Log = new dn.Log(500);
	public static var ME : App = new App();

	public var settings = { v:{ colorBlind:false } };

	function new() {}

	public function isInAppDir(path:String, isFile:Bool) return false;
}
