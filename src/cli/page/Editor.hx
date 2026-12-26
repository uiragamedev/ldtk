package page;

/** Command line stand-in: there is never an open editor. **/
class Editor {
	public static var ME : Editor = null;
	public static inline function exists() return false;

	public var camera : display.Camera;
	public var levelRender : { asyncPaint:(li:data.inst.LayerInstance, cx:Int, cy:Int, col:dn.Col)->Void, asyncErase:(li:data.inst.LayerInstance, cx:Int, cy:Int)->Void };
	public var ge : { emit:EditorTypes.GlobalEvent->Void };

	function setProjectFlag() {}
}
