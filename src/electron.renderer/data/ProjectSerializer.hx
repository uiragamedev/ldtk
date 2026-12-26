package data;

typedef BackupInfos = {
	var projectId: String;
	var backup: dn.FilePath;
	var date: Date;
	var crash: Bool;
}

/**
	Project serialization and backup listing, without any UI dependency.
	Shared by the editor (ui.ProjectSaver) and the command line tool (src/cli).
**/
class ProjectSerializer {
	public static function jsonStringify(p:data.Project, obj:Dynamic, ?skipHeader=false) {
		return dn.data.JsonPretty.stringify(
			obj,
			p.minifyJson ? Minified : Compact,
			skipHeader ? null : Const.JSON_HEADER
		);
	}

	/** `onProjectJson` can alter the main JSON object right before it's turned into a string. **/
	public static function prepareProjectSavingData(project:data.Project, forceSingleFile=false, ?onProjectJson:ldtk.Json.ProjectJson->Void) : FileSavingData {
		var savingData : FileSavingData = {
			projectJsonStr: "?",
			externLevels: [],
		}

		// Rebuild ToC
		project.updateTableOfContent();

		if( !project.externalLevels || forceSingleFile ) {
			// Full single JSON
			var projectJson = project.toJson();
			if( onProjectJson!=null )
				onProjectJson(projectJson);
			savingData.projectJsonStr = jsonStringify( project, projectJson );
		}
		else {
			// Separate level JSONs
			var idx = 0;
			for(w in project.worlds)
			for(l in w.levels)
				savingData.externLevels.push({
					jsonStr: !l.hasJsonCache() ? jsonStringify( project, l.toJson() ) : l.getCacheJsonString(),
					relPath: l.makeExternalRelPath(idx++),
					id: l.identifier,
				});

			// Build project JSON without level data
			var idx = 0;
			inline function _clearLevelData(levelJson:ldtk.Json.LevelJson) {
				Reflect.deleteField(levelJson, dn.data.JsonPretty.HEADER_VALUE_NAME);
				levelJson.layerInstances = null;
				levelJson.externalRelPath = project.getLevelAnywhere(levelJson.uid).makeExternalRelPath(idx++);
			}
			var trimmedProjectJson = project.toJson();
			if( project.hasFlag(MultiWorlds) ) {
				for(worldJson in trimmedProjectJson.worlds)
				for(levelJson in worldJson.levels)
					_clearLevelData(levelJson);
			}
			else {
				for(levelJson in trimmedProjectJson.levels)
					_clearLevelData(levelJson);
			}

			if( onProjectJson!=null )
				onProjectJson(trimmedProjectJson);
			savingData.projectJsonStr = jsonStringify( project, trimmedProjectJson );
		}

		return savingData;
	}



	/* BACKUP FILE MANAGEMENT *****************************************************/

	public static function extractBackupInfosFromFileName(backupAbsPath:String) : Null<BackupInfos> {
		var fp = dn.FilePath.fromFile(backupAbsPath);
		var backupDirReg = ~/(.*?)_([0-9]{4}-[0-9]{2}-[0-9]{2})_([0-9]{2}-[0-9]{2}-[0-9]{2})(_crash|)/gi;
		if( fp.getLastDirectory()==null || !backupDirReg.match(fp.getLastDirectory()) )
			return null;
		else {
			var date = Date.fromString( backupDirReg.matched(2)+" "+StringTools.replace(backupDirReg.matched(3),"-",":") );
			return {
				projectId: backupDirReg.matched(1),
				backup: fp,
				crash: backupDirReg.matched(4)!="",
				date: date,
			}
		}
	}

	public static inline function isBackupFile(filePath:String) {
		return extractBackupInfosFromFileName(filePath) != null;
	}

	public static inline function isCrashFile(backupAbsPath:String) {
		var inf = extractBackupInfosFromFileName(backupAbsPath);
		return inf!=null && inf.crash;
	}

	public static function hasBackupFiles(backupAbsDir:String) {
		var fp = dn.FilePath.fromDir(backupAbsDir);
		return NT.fileExists(fp.full) && NT.dirContainsAnyFile(fp.full);
	}

	public static function listBackupFiles(projectId:String, backupDirPath:String) : Array<BackupInfos> {
		var backupFp = dn.FilePath.fromDir(backupDirPath);
		if( !NT.fileExists(backupFp.full) )
			return [];

		var all : Array<BackupInfos> = [];
		for( bdir in NT.readDir(backupFp.full) ) {
			var path = backupFp.directoryWithSlash + bdir;
			if( !NT.isDirectory(path) )
				continue;

			if( bdir.indexOf(projectId)!=0 && bdir.indexOf("backup_")!=0 )
				continue;

			for( f in NT.readDir(path) ) {
				var ldtkPath = path+"/"+f;
				if( NT.isDirectory(ldtkPath) )
					continue;

				var ext = dn.FilePath.extractExtension(f);
				if( ext==null )
					continue;

				ext = ext.toLowerCase();
				if( ext=="json" || ext==Const.FILE_EXTENSION ) {
					var inf = extractBackupInfosFromFileName(ldtkPath);
					if( inf!=null )
						all.push(inf);
				}
			}
		}

		all.sort( (a,b)->-Reflect.compare( a.date.getTime(), b.date.getTime() ) );
		return all;
	}
}
