package ui;

/** Command line stand-in: notifications become warnings in the command output. **/
class Notification {
	public static function warning(str:String, ?sub:String) Cli.warn(str);
	public static function error(str:String, ?sub:String) Cli.warn(str);
	public static function copied(?name:String) {}
}
