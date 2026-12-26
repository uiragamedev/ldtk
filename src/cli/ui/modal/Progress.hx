package ui.modal;

typedef ProgressOp = {
	var label : String;
	var cb : Void->Void;
}

/** Command line stand-in: runs everything immediately. **/
class Progress {
	public function new(title:String, ?ops:Array<ProgressOp>, ?onComplete:Void->Void) {
		if( ops!=null )
			for(op in ops)
				op.cb();
		if( onComplete!=null )
			onComplete();
	}
}
