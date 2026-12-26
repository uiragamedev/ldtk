/** An error with a message meant for the user (no stack trace needed). **/
class CliError extends haxe.Exception {
	public var usage(default,null) : Bool;

	public function new(msg:String, usage=false) {
		super(msg);
		this.usage = usage;
	}

	/** "Unknown <what> "name". Available: ..." **/
	public static function unknown(what:String, name:Dynamic, available:Array<String>) {
		var known = available.length==0 ? "none exist" : available.join(", ");
		return new CliError('Unknown $what "$name". Available: $known');
	}
}
