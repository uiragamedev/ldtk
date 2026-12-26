/** Typed access to the values of an operation. Every key must be read once, so typos are reported. **/
class OpArgs {
	var o : Dynamic;
	var used : Map<String,Bool> = ["op"=>true];

	public function new(o:Dynamic) {
		if( Type.typeof(o)!=TObject )
			throw new CliError("Operations must be JSON objects");
		this.o = o;
	}

	/** TRUE if the key is present, even when its value is null **/
	public function has(k:String) {
		used.set(k, true);
		return Reflect.hasField(o, k);
	}

	public function any(k:String) : Dynamic {
		used.set(k, true);
		return Reflect.field(o, k);
	}

	public function optString(k:String) : Null<String> {
		var v = any(k);
		if( v!=null && !Std.isOfType(v,String) )
			throw new CliError('"$k" must be a string');
		return v;
	}

	public function string(k:String) : String {
		var v = optString(k);
		if( v==null )
			throw new CliError('"$k" is required');
		return v;
	}

	public function optInt(k:String) : Null<Int> {
		var v = any(k);
		return v==null ? null : checkInt(v, '"$k"');
	}

	public function int(k:String) : Int {
		var v = optInt(k);
		if( v==null )
			throw new CliError('"$k" is required');
		return v;
	}

	public function bool(k:String) : Bool {
		var v = any(k);
		if( v!=null && !Std.isOfType(v,Bool) )
			throw new CliError('"$k" must be true or false');
		return v==true;
	}

	/** Array of exactly `n` whole numbers **/
	public function optInts(k:String, n:Int) : Null<Array<Int>> {
		var v = any(k);
		return v==null ? null : checkInts(v, n, '"$k"');
	}

	public function optArray(k:String) : Null<Array<Dynamic>> {
		var v = any(k);
		if( v!=null && !Std.isOfType(v,Array) )
			throw new CliError('"$k" must be an array');
		return v;
	}

	public function optObject(k:String) : Null<Dynamic> {
		var v = any(k);
		if( v!=null && Type.typeof(v)!=TObject )
			throw new CliError('"$k" must be an object');
		return v;
	}

	public function checkNoUnknownKey() {
		for(k in Reflect.fields(o))
			if( !used.exists(k) )
				throw CliError.unknown("property", k, [ for(u in used.keys()) if( u!="op" ) u ]);
	}

	public static function checkInt(v:Dynamic, what:String) : Int {
		if( !Std.isOfType(v,Int) )
			throw new CliError('$what must be a whole number');
		return v;
	}

	public static function checkInts(v:Dynamic, n:Int, what:String) : Array<Int> {
		if( !Std.isOfType(v,Array) || (v:Array<Dynamic>).length!=n )
			throw new CliError('$what must be an array of $n whole numbers');
		return (v:Array<Dynamic>).map( e->checkInt(e, what+" values") );
	}
}
