package misc;

/**
	Remembers the state of the project files (main file and separate level files), to detect changes
	made by other programs, such as the command line tool or a version control system.
**/
class DiskState {
	var known : Null<String>;
	var knownPath : Null<String>;
	var lastSeen : Null<String>;

	public function new() {}

	/** Consider that current files match the project in memory **/
	public function remember(p:data.Project) {
		known = lastSeen = read(p);
		knownPath = p.filePath.full;
	}

	/** TRUE if files are different from the last known state **/
	public function hasChanged(p:data.Project) {
		if( known==null || knownPath!=p.filePath.full )
			return false; // new location ("save as", restored backup...)
		var cur = read(p);
		return cur!=null && cur!=known;
	}

	/** Same as `hasChanged`, but waits for two identical checks in a row, in case files are still being written. **/
	public function hasSettledChange(p:data.Project) {
		if( !hasChanged(p) )
			return false;
		var cur = read(p);
		var settled = cur==lastSeen;
		lastSeen = cur;
		return settled;
	}

	/** Null if the main file is missing **/
	static function read(p:data.Project) : Null<String> {
		try {
			var out = [ stat(p.filePath.full) ];
			if( p.externalLevels ) {
				var dir = p.getAbsExternalFilesDir();
				if( NT.fileExists(dir) )
					for(f in js.node.Fs.readdirSync(dir))
						if( dn.FilePath.extractExtension(f)==Const.LEVEL_EXTENSION )
							out.push( f+":"+stat(dir+"/"+f) );
			}
			return out.join("|");
		}
		catch(_) return null;
	}

	static function stat(path:String) : String {
		var s = js.node.Fs.statSync(path);
		return s.size+"@"+s.mtime.getTime();
	}
}
