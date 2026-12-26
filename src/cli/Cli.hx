import js.Node.process;

/**
	Command line tool to inspect and edit LDtk projects without the editor.
	See docs/CLI.md
**/
class Cli {
	static var USAGE = "ldtk-cli "+Const.getAppVersionStr(true)+" - inspect and edit LDtk projects

Usage:
  ldtk-cli inspect <project> [--level ID]                  Describe layers, entities, enums, tilesets and levels (JSON)
  ldtk-cli render-text <project> --level ID [--layer ID]   Print a level as text
  ldtk-cli apply <project> <ops.json | -> [--dry-run]      Run operations from a file, or from stdin with -
  ldtk-cli rebuild <project> [--level ID] [--dry-run]      Recalculate auto-layers
  ldtk-cli validate <project>                              Report problems, such as missing or invalid values

Exit codes: 0 success, 1 failure (nothing was saved), 2 wrong usage
Documentation: docs/CLI.md
";

	static var OPTIONS : Map<String, Array<String>> = [
		"inspect" => ["level"],
		"render-text" => ["level", "layer"],
		"apply" => ["dry-run"],
		"rebuild" => ["level", "dry-run"],
		"validate" => [],
	];

	static var warnings : Array<String> = [];

	public static function warn(str:String) {
		if( warnings.indexOf(str)<0 )
			warnings.push(str);
	}

	static function main() {
		Lang.t = new dn.data.GetText(); // no translation: texts are used as they are
		var code = try {
			run( process.argv.slice(2) );
		}
		catch(e:CliError) {
			fail(e.message);
			if( e.usage )
				write(2, USAGE);
			e.usage ? 2 : 1;
		}
		catch(e:haxe.Exception) {
			fail("Internal error: "+e.message);
			write(2, e.stack.toString()+"\n");
			1;
		}
		process.exit(code); // required: some library timers would keep Node alive
	}

	static function fail(msg:String) {
		write(2, haxe.Json.stringify({ ok:false, error:msg, warnings:warnings })+"\n");
	}

	/** Synchronous, because the process exits right after **/
	static function write(fd:Int, str:String) {
		var buf = js.node.Buffer.from(str);
		var pos = 0;
		while( pos<buf.length )
			try pos += js.node.Fs.writeSync(fd, buf, pos, buf.length-pos)
			catch(e:Dynamic) {
				var code : String = js.Syntax.code("({0}.unwrap ? {0}.unwrap() : {0}).code", e);
				if( code=="EPIPE" )
					return;
				if( code!="EAGAIN" ) // EAGAIN: the reader is slower than us, try again
					throw e;
			}
	}

	static function printJson(o:Dynamic) {
		write(1, haxe.Json.stringify(o, null, "  ")+"\n");
	}


	static function run(args:Array<String>) : Int {
		if( args.length==0 )
			throw new CliError("Missing command", true);

		if( args.indexOf("--help")>=0 || args.indexOf("-h")>=0 || args[0]=="help" ) {
			write(1, USAGE);
			return 0;
		}

		if( args[0]=="--version" ) {
			write(1, Const.getAppVersionStr(true)+"\n");
			return 0;
		}

		// Parse arguments
		var cmd = args.shift();
		if( !OPTIONS.exists(cmd) )
			throw new CliError('Unknown command "$cmd"', true);
		var allowed = OPTIONS.get(cmd);
		var opts : Map<String,String> = new Map();
		var values = [];
		while( args.length>0 ) {
			var a = args.shift();
			if( a.substr(0,2)!="--" ) {
				values.push(a);
				continue;
			}
			var name = a.substr(2);
			if( allowed.indexOf(name)<0 )
				throw new CliError('Unknown option "$a" for $cmd', true);
			if( name=="dry-run" )
				opts.set(name, "true");
			else if( args.length==0 )
				throw new CliError('Missing value after $a', true);
			else
				opts.set(name, args.shift());
		}
		if( values.length != (cmd=="apply" ? 2 : 1) )
			throw new CliError( cmd=="apply" ? "Expected a project and an operations file" : "Expected one project file", true );
		if( cmd=="render-text" && !opts.exists("level") )
			throw new CliError("render-text requires --level", true);

		var cp = new CliProject(values[0]);
		var dryRun = opts.exists("dry-run");

		switch cmd {
			case "inspect":
				printJson( opts.exists("level") ? Inspect.level(cp, cp.getLevel(opts.get("level"))) : Inspect.project(cp) );

			case "render-text":
				write(1, Inspect.renderText(cp, cp.getLevel(opts.get("level")), opts.get("layer")) );

			case "validate":
				var problems = Inspect.validate(cp);
				printJson({ ok:problems.length==0, problems:problems, warnings:warnings });
				return problems.length==0 ? 0 : 1;

			case "rebuild":
				var levels = opts.exists("level") ? [ cp.getLevel(opts.get("level")) ] : cp.getAllLevels();
				for(l in levels)
					cp.markRulesDirty(l);
				var files = cp.save(dryRun);
				printJson({ ok:true, saved:!dryRun, levels:levels.map(l->l.identifier), files:files, warnings:warnings });

			case "apply":
				var ops = new Ops(cp);
				ops.runAll( readOps(values[1]) );
				var files = cp.save(dryRun);
				ops.refreshNames();
				printJson({ ok:true, saved:!dryRun, operations:ops.results, refs:ops.getRefIids(), files:files, warnings:warnings });
		}
		return 0;
	}


	static function readOps(path:String) : Array<Dynamic> {
		var raw = try js.node.Fs.readFileSync( path=="-" ? cast 0 : path, "utf8" )
			catch(_) throw new CliError('Cannot read operations from "$path"');
		var json : Dynamic = try haxe.Json.parse( StringTools.replace(raw, "\uFEFF", "") )
			catch(e:Dynamic) throw new CliError('Operations are not valid JSON: $e');
		var ops : Dynamic = Type.typeof(json)==TObject ? json.ops : null;
		if( !Std.isOfType(ops, Array) )
			throw new CliError('Expected an object like {"ops": [ ... ]}');
		return ops;
	}
}
