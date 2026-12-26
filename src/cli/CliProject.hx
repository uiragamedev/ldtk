import js.node.Fs;

/** Loads a project, tracks what was modified, and saves it safely. **/
class CliProject {
	public var project(default,null) : data.Project;
	var original : ldtk.Json.ProjectJson;

	/** Content of each project file when it was loaded, to detect changes made by someone else meanwhile **/
	var loadedFiles : Map<String,String> = new Map();
	var originalBgPos : Map<String,Dynamic> = new Map(); // level IID => __bgPos

	/** Level names in the file when it was loaded => IID **/
	var initialNames : Map<String,String> = new Map();

	var dirtyLevels : Map<String,data.Level> = new Map();
	var dirtyRules : Map<String,data.Level> = new Map();


	public function new(path:String) {
		if( !NT.fileExists(path) || NT.isDirectory(path) )
			throw new CliError('Project file not found: $path');

		path = StringTools.replace( Fs.realpathSync(path), "\\", "/" );
		var raw = readFile(path);
		original = parse(path, raw);
		if( original.defs==null || original.jsonVersion==null )
			throw new CliError('Not an LDtk project: $path');
		checkVersion(original.jsonVersion);
		if( data.ProjectSerializer.isBackupFile(path) )
			throw new CliError("This file is an LDtk backup. Restore it from the editor first.");

		var json : ldtk.Json.ProjectJson = haxe.Json.parse(raw); // separate copy: loading alters this object
		project = data.Project.fromJson(path, json);
		if( project.externalLevels )
			loadExternalLevels();
		project.resetQuickLevelAccesses();
		initBgPos(original.levels);
		if( original.worlds!=null )
			for(w in original.worlds)
				initBgPos(w.levels);

		for(l in getAllLevels())
			initialNames.set(l.identifier, l.iid);

		loadImages();
		project.tidy();
	}

	static function readFile(path:String) : String {
		return try Fs.readFileSync(path, "utf8") catch(e:Dynamic) throw new CliError('Cannot read $path: $e');
	}

	function parse(path:String, raw:String) : Dynamic {
		loadedFiles.set(path, raw);
		return try haxe.Json.parse(raw) catch(e:Dynamic) throw new CliError('$path is not valid JSON: $e');
	}

	function checkVersion(v:String) {
		var cur = Const.getJsonVersion();
		if( v==cur )
			return;
		if( dn.Version.lower(v, cur, false) )
			throw new CliError('This project uses the older format $v (this tool uses $cur). Open and save it in LDtk first.');
		throw new CliError('This project uses format $v, but this tool only supports $cur. Update the tool.');
	}

	function loadExternalLevels() {
		for(w in project.worlds)
		for(i in 0...w.levels.length) {
			var l = w.levels[i];
			var path = project.makeAbsoluteFilePath(l.externalRelPath, false);
			if( path==null || !NT.fileExists(path) )
				throw new CliError('Level file not found: ${l.externalRelPath} (level ${l.identifier})');
			var json : ldtk.Json.LevelJson = parse(path, readFile(path));
			originalBgPos.set(json.iid, json.__bgPos);
			w.levels[i] = data.Level.fromJson(project, w, json, true);
		}
	}

	function initBgPos(levels:Array<ldtk.Json.LevelJson>) {
		if( levels!=null )
			for(l in levels)
				if( l.__bgPos!=null )
					originalBgPos.set(l.iid, l.__bgPos);
	}

	/** Auto-layers need to know which tiles are opaque. This is usually cached in the project, otherwise read images. **/
	function loadImages() {
		for(td in project.defs.tilesets) {
			if( !td.hasAtlasPointer() || @:privateAccess td.opaqueTiles!=null )
				continue;
			var img = td.embedAtlas!=null ? project.getOrLoadEmbedImage(td.embedAtlas)
				: td.relPath!=null && NT.fileExists( project.makeAbsoluteFilePath(td.relPath) ) ? project.getOrLoadImage(td.relPath)
				: null;
			if( img!=null && img.pixels.width==td.pxWid && img.pixels.height==td.pxHei )
				td.buildPixelData(true);
			else
				Cli.warn('Image of tileset "${td.identifier}" is missing or was changed: auto-layers using it may be inaccurate until the project is saved in LDtk.');
		}
	}


	/* LOOKUPS ****************************************************************/

	public function getAllLevels() : Array<data.Level> {
		var all = [];
		for(w in project.worlds)
			all = all.concat(w.levels);
		return all;
	}

	/**
		Find a level by name or IID.

		LDtk renumbers auto-named levels when others are added or removed. So names keep the meaning they had in the
		loaded file, otherwise the operations of a batch could silently apply to the wrong level.
	**/
	public function getLevel(id:String) : data.Level {
		var all = getAllLevels();
		var clean = data.Project.cleanupIdentifier(id, project.identifierStyle);

		for(l in all)
			if( l.iid==id || !l.useAutoIdentifier && ( l.identifier==id || l.identifier==clean ) )
				return l;

		for(name in [id, clean])
			if( name!=null && initialNames.exists(name) ) {
				for(l in all)
					if( l.iid==initialNames.get(name) )
						return l;
				throw new CliError('Level "$id" was deleted by a previous operation');
			}

		for(l in all)
			if( l.identifier==id || l.identifier==clean )
				return l;
		throw CliError.unknown("level", id, all.map(l->l.identifier));
	}

	public function getWorld(id:Null<String>) : data.World {
		if( id==null ) {
			if( project.worlds.length>1 )
				throw new CliError('This project has several worlds, "world" is required. Available: '+project.worlds.map(w->w.identifier).join(", "));
			return project.worlds[0];
		}
		for(w in project.worlds)
			if( w.identifier==id || w.iid==id )
				return w;
		throw CliError.unknown("world", id, project.worlds.map(w->w.identifier));
	}

	public function getLayer(l:data.Level, id:String) : data.inst.LayerInstance {
		for(li in l.layerInstances)
			if( li.def.identifier==id || li.iid==id )
				return li;
		throw CliError.unknown("layer", id, l.layerInstances.map(li->li.def.identifier));
	}


	/* CHANGES ****************************************************************/

	public inline function markDirty(l:data.Level) {
		dirtyLevels.set(l.iid, l);
	}

	/** Also recalculate auto-layers **/
	public inline function markRulesDirty(l:data.Level) {
		markDirty(l);
		dirtyRules.set(l.iid, l);
	}

	public function markAllDirty() {
		for(l in getAllLevels())
			markDirty(l);
	}

	function applyChanges() {
		project.tidy();

		// Cached JSON of unmodified levels doesn't preserve backslashes: generate it again
		for(raw in loadedFiles)
			if( raw.indexOf("\\\\")>=0 )
				markAllDirty();

		for(l in getAllLevels()) {
			if( dirtyRules.exists(l.iid) )
				for(li in l.layerInstances) {
					li.recountAllIntGridValues();
					li.applyAllRules();
				}

			if( dirtyLevels.exists(l.iid) )
				l.invalidateJsonCache();
		}

		for(name in initialNames.keyValueIterator())
			for(l in getAllLevels())
				if( l.iid==name.value && l.useAutoIdentifier && l.identifier!=name.key )
					Cli.warn('Auto-named level "${name.key}" is now "${l.identifier}"');

		// Background info needs the actual image: load it, or keep the original values
		for(l in getAllLevels()) {
			if( l.hasJsonCache() || l.bgRelPath==null )
				continue;
			if( NT.fileExists( project.makeAbsoluteFilePath(l.bgRelPath) ) )
				project.getOrLoadImage(l.bgRelPath);
			if( !project.isImageLoaded(l.bgRelPath) ) {
				Cli.warn('Background image of level "${l.identifier}" could not be read: ${l.bgRelPath}');
				var json = l.toJson();
				json.__bgPos = originalBgPos.get(l.iid);
				@:privateAccess l.setJsonCache(json, false);
			}
		}
	}

	function warnAboutSkippedExports() {
		var skipped = [];
		if( project.getImageExportMode()!=None ) skipped.push("PNG images");
		if( project.exportTiled ) skipped.push("Tiled files");
		if( project.simplifiedExport ) skipped.push("Simplified format");
		if( skipped.length>0 )
			Cli.warn("Not updated by this tool: "+skipped.join(", ")+". Save the project in LDtk to refresh them.");
		if( project.getCustomCommmands(BeforeSave).length + project.getCustomCommmands(AfterSave).length > 0 )
			Cli.warn("The custom commands of this project were not run.");
	}


	/* SAVING *****************************************************************/

	/** Return the list of written (and deleted) files, relative to the project dir. **/
	public function save(dryRun:Bool) : { written:Array<String>, deleted:Array<String> } {
		applyChanges();

		var saving = data.ProjectSerializer.prepareProjectSavingData(project, restoreUneditedValues);

		// List output files: the main one comes last, so it never points at files that don't exist yet
		var out : Array<{ path:String, content:String }> = [];
		for(l in saving.externLevels)
			out.push({ path:project.makeAbsoluteFilePath(l.relPath), content:l.jsonStr });
		out.push({ path:project.filePath.full, content:saving.projectJsonStr });

		// Never write something that couldn't be read again
		for(f in out)
			try haxe.Json.parse(f.content)
			catch(e:Dynamic) throw new CliError('Nothing was saved: generated file would be corrupted (${f.path}: $e)');

		var kept = new Map();
		for(f in out)
			kept.set(f.path, true);
		var deleted = [ for(p in loadedFiles.keys()) if( !kept.exists(p) ) p ];
		out = out.filter( f->loadedFiles.get(f.path)!=f.content );

		if( out.length + deleted.length > 0 ) {
			warnAboutSkippedExports();
			if( !dryRun ) {
				checkUnchangedOnDisk(out);
				if( project.backupOnSave )
					backup();
				writeAll(out);
				for(p in deleted)
					Fs.unlinkSync(p);
			}
		}

		return {
			written: out.map( f->project.makeRelativeFilePath(f.path) ),
			deleted: deleted.map( p->project.makeRelativeFilePath(p) ),
		}
	}

	/** Definitions are never edited here: keep what can't be recalculated without images. **/
	function restoreUneditedValues(json:ldtk.Json.ProjectJson) {
		json.appBuildId = original.appBuildId;
		for(td in json.defs.tilesets)
			if( td.cachedPixelData==null )
				for(oldTd in original.defs.tilesets)
					if( oldTd.uid==td.uid )
						td.cachedPixelData = oldTd.cachedPixelData;
	}

	function checkUnchangedOnDisk(out:Array<{ path:String, content:String }>) {
		for(path in loadedFiles.keys())
			if( !NT.fileExists(path) || readFile(path)!=loadedFiles.get(path) )
				throw new CliError('Nothing was saved: $path was modified by another program meanwhile. Try again.');
		for(f in out)
			if( !loadedFiles.exists(f.path) && NT.fileExists(f.path) )
				throw new CliError('Nothing was saved: ${f.path} already exists but does not belong to this project.');
	}

	function writeAll(out:Array<{ path:String, content:String }>) {
		var temps = [];
		try {
			for(f in out) {
				NT.createDirs( dn.FilePath.fromFile(f.path).directory );
				var tmp = f.path+".tmp"+js.Node.process.pid;
				temps.push(tmp);
				Fs.writeFileSync(tmp, f.content);
				if( NT.fileExists(f.path) )
					Fs.chmodSync(tmp, Fs.statSync(f.path).mode);
			}
			for(i in 0...out.length)
				Fs.renameSync(temps[i], out[i].path);
		}
		catch(e:Dynamic) {
			for(t in temps)
				NT.removeFile(t);
			throw new CliError('Saving failed: $e');
		}
	}

	/** Same layout as backups made by the editor, so they can be restored from there **/
	function backup() {
		var dir = project.getAbsBackupDir();
		var target = dir+"/"+project.makeBackupDirName();
		for(path in loadedFiles.keys()) {
			var to = target+"/"+project.makeRelativeFilePath(path);
			NT.createDirs( dn.FilePath.fromFile(to).directory );
			Fs.writeFileSync(to, loadedFiles.get(path));
		}
		var all = data.ProjectSerializer.listBackupFiles(project.getBackupId(), dir);
		while( all.length>project.backupLimit )
			NT.removeDir( all.pop().backup.directory );
	}
}
