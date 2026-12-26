import data.inst.EntityInstance;
import data.inst.FieldInstance;
import data.inst.LayerInstance;

/** Runs operations on a project, in memory. **/
class Ops {
	static var NAMES = [
		"createLevel", "updateLevel", "duplicateLevel", "deleteLevel", "setLevelFields",
		"paintIntGrid", "paintTiles", "eraseTiles",
		"addEntity", "updateEntity", "deleteEntity",
	];

	var cp : CliProject;
	var project(get,never) : data.Project; inline function get_project() return cp.project;

	/** One short summary for each operation **/
	public var results(default,null) : Array<Dynamic> = [];

	/** Names given to entities, to use them in later operations **/
	var refs : Map<String,EntityInstance> = new Map();
	var touchedEntities : Array<EntityInstance> = [];
	var movedLevels : Array<data.Level> = [];

	public function new(cp:CliProject) {
		this.cp = cp;
	}

	public function getRefIids() : Dynamic {
		var o = {};
		for(r in refs.keyValueIterator())
			Reflect.setField(o, r.key, r.value.iid);
		return o;
	}

	public function runAll(ops:Array<Dynamic>) {
		for(i in 0...ops.length) {
			var name : Dynamic = Type.typeof(ops[i])==TObject ? ops[i].op : null;
			try {
				var a = new OpArgs(ops[i]);
				var result = run(name, a);
				a.checkNoUnknownKey();
				results.push(result);
			}
			catch(e:CliError)
				throw new CliError('ops[$i]' + (name==null ? "" : ' ($name)') + ': ${e.message}');
		}
		finalChecks();
	}

	function run(name:Dynamic, a:OpArgs) : Dynamic {
		return switch name {
			case "createLevel": createLevel(a);
			case "updateLevel": updateLevel(a);
			case "duplicateLevel": duplicateLevel(a);
			case "deleteLevel": deleteLevel(a);
			case "setLevelFields": setLevelFields(a);
			case "paintIntGrid": paintIntGrid(a);
			case "paintTiles": paintTiles(a);
			case "eraseTiles": eraseTiles(a);
			case "addEntity": addEntity(a);
			case "updateEntity": updateEntity(a);
			case "deleteEntity": deleteEntity(a);
			case _: throw CliError.unknown("operation", name, NAMES);
		}
	}

	/** Auto-named levels may have been renamed since the operation **/
	public function refreshNames() {
		for(r in results)
			for(l in cp.getAllLevels())
				if( r.levelIid==l.iid )
					r.level = l.identifier;
	}

	/** Things that are suspicious, but allowed by the editor **/
	function finalChecks() {
		for(ei in touchedEntities)
			for(fi in ei.fieldInstances) {
				var err = fi.getFirstErrorInValues(ei);
				if( err!=null )
					Cli.warn('Entity ${ei.def.identifier} (${ei.iid}) in level "${ei._li.level.identifier}": field "${fi.def.identifier}": $err');
			}

		for(l in movedLevels)
			switch l._world.worldLayout {
				case LinearHorizontal, LinearVertical:
				case Free, GridVania:
					for(ol in l._world.levels)
						if( ol!=l && ol.worldDepth==l.worldDepth && dn.Lib.rectangleOverlaps(l.worldX,l.worldY,l.pxWid,l.pxHei, ol.worldX,ol.worldY,ol.pxWid,ol.pxHei) )
							Cli.warn('Level "${l.identifier}" overlaps level "${ol.identifier}"');
			}
	}


	/* LEVELS *****************************************************************/

	function levelResult(op:String, l:data.Level) : Dynamic {
		return { op:op, level:l.identifier, levelIid:l.iid };
	}

	static inline function isLinear(w:data.World) {
		return switch w.worldLayout {
			case LinearHorizontal, LinearVertical: true;
			case Free, GridVania: false;
		}
	}

	function renameLevel(l:data.Level, id:String) {
		var clean = data.Project.cleanupIdentifier(id, project.identifierStyle);
		if( clean==null )
			throw new CliError('"$id" is not a valid level name: use letters, digits and _');
		if( !project.isLevelIdentifierUnique(clean, l) )
			throw new CliError('A level named "$clean" already exists');
		if( clean!=id )
			Cli.warn('Level "$id" was named "$clean" to match the project naming style');
		l.identifier = clean;
		l.useAutoIdentifier = false;
	}

	/** Read x/y/depth, common to several operations **/
	function placeLevel(l:data.Level, a:OpArgs, required:Bool) {
		var x = a.optInt("x");
		var y = a.optInt("y");
		if( isLinear(l._world) ) {
			if( x!=null || y!=null )
				Cli.warn('"x" and "y" were ignored: levels are positioned automatically in this world');
		}
		else {
			if( required && x==null ) throw new CliError('"x" is required');
			if( required && y==null ) throw new CliError('"y" is required');
			if( x!=null ) l.worldX = x;
			if( y!=null ) l.worldY = y;
			checkWorldGrid(l._world, "x", x, l._world.worldGridWidth);
			checkWorldGrid(l._world, "y", y, l._world.worldGridHeight);
		}
		if( a.has("depth") )
			l.worldDepth = a.int("depth");
		movedLevels.push(l);
	}

	function checkWorldGrid(w:data.World, name:String, v:Null<Int>, grid:Int) {
		if( w.worldLayout==GridVania && v!=null && v%grid!=0 )
			throw new CliError('"$name" must be a multiple of $grid in this GridVania world');
	}

	function readSize(w:data.World, a:OpArgs, key:String, def:Int, worldGrid:Int) : Int {
		var v = a.optInt(key);
		if( v==null )
			return def;
		if( v<=0 )
			throw new CliError('"$key" must be greater than 0');
		checkWorldGrid(w, key, v, worldGrid);
		var grid = project.getSmartLevelGridSize();
		if( v%grid!=0 )
			Cli.warn('Level $key $v is not a multiple of the grid size ($grid)');
		return v;
	}

	function readBgColor(l:data.Level, a:OpArgs) {
		if( a.has("bgColor") )
			@:privateAccess l.bgColor = a.any("bgColor")==null ? null : parseColor(a.string("bgColor"));
	}

	static function parseColor(v:Dynamic) : Int {
		if( !Std.isOfType(v,String) || !~/^#[0-9a-f]{6}$/i.match(v) )
			throw new CliError('Invalid color "$v", expected something like "#ff8800"');
		return dn.legacy.Color.hexToInt(v);
	}

	function createLevel(a:OpArgs) {
		var w = cp.getWorld( a.optString("world") );
		var idx = null;
		var after = a.optString("after");
		if( after!=null ) {
			var prev = cp.getLevel(after);
			if( prev._world!=w )
				throw new CliError('Level "$after" is in another world');
			idx = w.levels.indexOf(prev)+1;
		}
		var wid = readSize(w, a, "width", w.defaultLevelWidth, w.worldGridWidth);
		var hei = readSize(w, a, "height", w.defaultLevelHeight, w.worldGridHeight);

		var l = w.createLevel(idx);
		l.pxWid = wid;
		l.pxHei = hei;
		placeLevel(l, a, true);
		readBgColor(l, a);
		var id = a.optString("id");
		if( id!=null )
			renameLevel(l, id);
		onWorldChange(w);
		cp.markRulesDirty(l);
		return levelResult("createLevel", l);
	}

	function updateLevel(a:OpArgs) {
		var l = cp.getLevel( a.string("level") );
		var wid = readSize(l._world, a, "width", l.pxWid, l._world.worldGridWidth);
		var hei = readSize(l._world, a, "height", l.pxHei, l._world.worldGridHeight);
		if( wid!=l.pxWid || hei!=l.pxHei ) {
			for(ei in getEntities(l))
				if( !ei.def.allowOutOfBounds && ( ei.x>=wid || ei.y>=hei ) )
					forgetEntity(ei);
			l.applyNewBounds(0, 0, wid, hei);
			cp.markRulesDirty(l);
		}
		placeLevel(l, a, false);
		readBgColor(l, a);
		var id = a.optString("id");
		if( id!=null )
			renameLevel(l, id);
		onWorldChange(l._world);
		return levelResult("updateLevel", l);
	}

	function duplicateLevel(a:OpArgs) {
		var source = cp.getLevel( a.string("level") );
		var l = source._world.duplicateLevel(source);
		placeLevel(l, a, true);
		var id = a.optString("id");
		if( id!=null )
			renameLevel(l, id);
		onWorldChange(l._world);
		cp.markDirty(l);
		return levelResult("duplicateLevel", l);
	}

	function deleteLevel(a:OpArgs) {
		var l = cp.getLevel( a.string("level") );
		var w = l._world;
		if( w.levels.length<=1 )
			throw new CliError("The last level of a world cannot be deleted");
		for(ei in getEntities(l))
			forgetEntity(ei);
		w.removeLevel(l);
		movedLevels = movedLevels.filter( ml->ml!=l );
		onWorldChange(w);
		return levelResult("deleteLevel", l);
	}

	/** Neighbours and world positions of other levels may have changed **/
	function onWorldChange(w:data.World) {
		w.reorganizeWorld();
		for(l in w.levels)
			cp.markDirty(l);
	}

	function setLevelFields(a:OpArgs) {
		var l = cp.getLevel( a.string("level") );
		var fields = a.optObject("fields");
		if( fields==null )
			throw new CliError('"fields" is required');
		for(name in Reflect.fields(fields)) {
			var fd = findField(project.defs.levelFields, name);
			setField( l.getFieldInstance(fd,true), null, Reflect.field(fields,name) );
		}
		cp.markRulesDirty(l); // fields can control biomes
		return levelResult("setLevelFields", l);
	}


	/* CELLS ******************************************************************/

	function getLayerOfType(l:data.Level, id:String, type:ldtk.Json.LayerType) : LayerInstance {
		var li = cp.getLayer(l, id);
		if( li.def.type!=type )
			throw new CliError('Layer "$id" is of type ${li.def.type}, but this operation requires $type');
		return li;
	}

	/**
		Read target cells, from either "cells", "rect" or "rows"+"legend".
		`each` receives the legend value when using "rows", or `value` otherwise.
	**/
	function iterateCells(li:LayerInstance, a:OpArgs, allowRows:Bool, value:Dynamic, each:(cx:Int, cy:Int, value:Dynamic)->Void) : Int {
		var cells = a.optArray("cells");
		var rect = a.optInts("rect", 4);
		var rows = allowRows ? a.optArray("rows") : null;
		var n = (cells!=null?1:0) + (rect!=null?1:0) + (rows!=null?1:0);
		if( n!=1 )
			throw new CliError( allowRows ? 'Exactly one of "cells", "rect" or "rows" is required' : 'Exactly one of "cells" or "rect" is required' );

		var count = 0;
		function _add(cx:Int, cy:Int, v:Dynamic) {
			if( !li.isValid(cx,cy) )
				throw new CliError('Cell [$cx,$cy] is outside of layer "${li.def.identifier}" (${li.cWid} x ${li.cHei} cells)');
			each(cx, cy, v);
			count++;
		}

		if( cells!=null )
			for(c in cells) {
				var pt = OpArgs.checkInts(c, 2, 'Each cell');
				_add(pt[0], pt[1], value);
			}
		else if( rect!=null ) {
			if( rect[2]<=0 || rect[3]<=0 )
				throw new CliError('"rect" is [x, y, width, height], and its size must be greater than 0');
			// Check corners first, to avoid iterating over a huge invalid area
			for(pt in [ [rect[0],rect[1]], [rect[0]+rect[2]-1, rect[1]+rect[3]-1] ])
				if( !li.isValid(pt[0],pt[1]) )
					throw new CliError('"rect" goes outside of layer "${li.def.identifier}" (${li.cWid} x ${li.cHei} cells)');
			for(cy in rect[1]...rect[1]+rect[3])
			for(cx in rect[0]...rect[0]+rect[2])
				_add(cx, cy, value);
		}
		else {
			var legend = a.optObject("legend");
			if( legend==null )
				throw new CliError('"legend" is required with "rows"');
			var at = a.optInts("at", 2);
			if( at==null )
				at = [0,0];
			for(y in 0...rows.length) {
				if( !Std.isOfType(rows[y],String) )
					throw new CliError('"rows" must be an array of strings');
				var row : String = rows[y];
				for(x in 0...row.length) {
					var c = row.charAt(x);
					if( Reflect.hasField(legend,c) )
						_add(at[0]+x, at[1]+y, Reflect.field(legend,c));
					else if( c!=" " ) // spaces leave cells untouched
						throw new CliError('Character "$c" in rows[$y] is missing from "legend"');
				}
			}
		}
		return count;
	}

	function resolveIntGridValue(li:LayerInstance, v:Dynamic) : Int {
		if( v==null || v==0 )
			return 0;
		for(iv in li.def.getAllIntGridValues())
			if( iv.value==v || iv.identifier!=null && iv.identifier==v )
				return iv.value;
		throw CliError.unknown("IntGrid value", v, ["0 (empty)"].concat( li.def.getAllIntGridValues().map( iv->iv.value+(iv.identifier==null ? "" : ' (${iv.identifier})') ) ));
	}

	function paintIntGrid(a:OpArgs) : Dynamic {
		var l = cp.getLevel( a.string("level") );
		var li = getLayerOfType(l, a.string("layer"), IntGrid);
		var value = null;
		if( a.any("rows")==null ) {
			if( !a.has("value") )
				throw new CliError('"value" is required with "cells" or "rect", and "legend" with "rows"');
			value = resolveIntGridValue(li, a.any("value"));
		}
		var n = iterateCells(li, a, true, value, (cx,cy,v)->{
			var iv = resolveIntGridValue(li, v);
			if( iv==0 )
				li.removeIntGrid(cx, cy, false);
			else
				li.setIntGrid(cx, cy, iv, false);
		});
		cp.markRulesDirty(l);
		return { op:"paintIntGrid", level:l.identifier, levelIid:l.iid, layer:li.def.identifier, cells:n };
	}

	/** A tile is either an ID, or its [column, row] in the tileset. Null means "no tile". **/
	function resolveTile(li:LayerInstance, v:Dynamic) : Null<Int> {
		if( v==null )
			return null;
		var td = li.getTilesetDef();
		if( td==null )
			throw new CliError('Layer "${li.def.identifier}" has no tileset');
		var size = '${td.cWid} x ${td.cHei} tiles';
		if( Std.isOfType(v,Array) ) {
			var pt = OpArgs.checkInts(v, 2, "Tile coordinates");
			if( pt[0]<0 || pt[1]<0 || pt[0]>=td.cWid || pt[1]>=td.cHei )
				throw new CliError('Tile [${pt.join(",")}] is outside of tileset "${td.identifier}" ($size)');
			return pt[0] + pt[1]*td.cWid;
		}
		var id = OpArgs.checkInt(v, "Tile ID");
		if( id<0 || id>=td.cWid*td.cHei )
			throw new CliError('Tile $id is outside of tileset "${td.identifier}" ($size)');
		return id;
	}

	function paintTiles(a:OpArgs) : Dynamic {
		var l = cp.getLevel( a.string("level") );
		var li = getLayerOfType(l, a.string("layer"), Tiles);
		var flips = (a.bool("flipX") ? 1 : 0) + (a.bool("flipY") ? 2 : 0);
		var stack = a.bool("stack");
		var tile = null;
		if( a.any("rows")==null ) {
			tile = a.any("tile");
			if( tile==null )
				throw new CliError('"tile" is required with "cells" or "rect", and "legend" with "rows"');
		}
		var n = iterateCells(li, a, true, tile, (cx,cy,v)->li.addGridTile(cx, cy, resolveTile(li,v), flips, stack, false));
		cp.markRulesDirty(l); // tiles can hide auto-layer tiles
		return { op:"paintTiles", level:l.identifier, levelIid:l.iid, layer:li.def.identifier, cells:n };
	}

	function eraseTiles(a:OpArgs) : Dynamic {
		var l = cp.getLevel( a.string("level") );
		var li = getLayerOfType(l, a.string("layer"), Tiles);
		var n = iterateCells(li, a, false, null, (cx,cy,_)->li.removeAllGridTiles(cx, cy, false));
		cp.markRulesDirty(l);
		return { op:"eraseTiles", level:l.identifier, levelIid:l.iid, layer:li.def.identifier, cells:n };
	}


	/* ENTITIES ***************************************************************/

	static function getEntities(l:data.Level) : Array<EntityInstance> {
		var all = [];
		for(li in l.layerInstances)
			all = all.concat(li.entityInstances);
		return all;
	}

	/** Clear references to an entity that is about to be removed **/
	function forgetEntity(ei:EntityInstance) {
		for(other in project.getEntityInstancesReferingTo(ei))
			cp.markDirty(other._li.level);
		project.removeAnyFieldRefsTo(ei);
		project.unregisterEntityIid(ei.iid);
		project.unregisterAllReverseIidRefsFor(ei);
		touchedEntities.remove(ei);
		for(name in [ for(r in refs.keyValueIterator()) if( r.value==ei ) r.key ])
			refs.remove(name);
	}

	/** Find an entity using its "ref" name or its IID **/
	function findEntity(nameOrIid:String) : EntityInstance {
		if( refs.exists(nameOrIid) )
			return refs.get(nameOrIid);
		var ei = project.getEntityInstanceByIid(nameOrIid);
		if( ei==null )
			throw new CliError('Unknown entity "$nameOrIid": use the IID of an entity, or a "ref" given earlier in the same batch');
		return ei;
	}

	function readTargetEntity(a:OpArgs) : EntityInstance {
		var iid = a.optString("iid");
		var ref = a.optString("ref");
		if( (iid==null) == (ref==null) )
			throw new CliError('Exactly one of "iid" or "ref" is required');
		return findEntity( iid!=null ? iid : ref );
	}

	function entityResult(op:String, ei:EntityInstance) : Dynamic {
		return { op:op, entity:ei.def.identifier, iid:ei.iid, level:ei._li.level.identifier, levelIid:ei._li.level.iid };
	}

	function pickEntityLayer(l:data.Level, id:Null<String>, ed:data.def.EntityDef) : LayerInstance {
		if( id!=null )
			return getLayerOfType(l, id, Entities);
		var all = l.layerInstances.filter( li->li.def.type==Entities && isAllowedInLayer(li,ed) );
		if( all.length!=1 )
			throw new CliError( all.length==0
				? 'No layer accepts entity "${ed.identifier}"'
				: '"layer" is required, because several layers accept entity "${ed.identifier}": '+all.map(li->li.def.identifier).join(", ") );
		return all[0];
	}

	static function isAllowedInLayer(li:LayerInstance, ed:data.def.EntityDef) {
		var ld = li.def;
		return ( ld.requiredTags.isEmpty() || ed.tags.hasAnyTagFoundIn(ld.requiredTags) )
			&& ( ld.excludedTags.isEmpty() || !ed.tags.hasAnyTagFoundIn(ld.excludedTags) );
	}

	/** Read position, size and fields **/
	function readEntityProps(ei:EntityInstance, a:OpArgs, posRequired:Bool) {
		var li = ei._li;
		var ed = ei.def;

		// Size
		for(k in ["width","height"]) {
			var v = a.optInt(k);
			if( v==null )
				continue;
			var isX = k=="width";
			if( isX && !ed.resizableX || !isX && !ed.resizableY )
				throw new CliError('Entity "${ed.identifier}" is not resizable: "$k" cannot be changed');
			var min = isX ? ed.minWidth : ed.minHeight;
			var max = isX ? ed.maxWidth : ed.maxHeight;
			if( v<=0 || min!=null && v<min || max!=null && v>max )
				throw new CliError('"$k" is out of range for entity "${ed.identifier}" (min=${min==null ? 1 : min}, max=${max==null ? "none" : Std.string(max)})');
			if( isX ) ei.customWidth = v else ei.customHeight = v;
		}
		if( ed.keepAspectRatio && ( a.has("width") || a.has("height") ) )
			if( Math.abs( ei.width/ei.height - ed.width/ed.height ) > 0.01 )
				Cli.warn('Entity "${ed.identifier}" should keep its aspect ratio (${ed.width} x ${ed.height})');

		// Position
		var cell = a.optInts("cell", 2);
		var px = a.optInts("px", 2);
		if( cell!=null && px!=null || posRequired && cell==null && px==null )
			throw new CliError('Exactly one of "cell" or "px" is required');
		if( cell!=null ) {
			// Same as the editor when snapping to the grid
			ei.x = M.round( (cell[0]+ed.pivotX) * li.def.gridSize );
			ei.y = M.round( (cell[1]+ed.pivotY) * li.def.gridSize );
			if( !ed.allowOutOfBounds && !li.isValid(cell[0],cell[1]) )
				throw new CliError('Cell [${cell.join(",")}] is outside of the level (${li.cWid} x ${li.cHei} cells)');
		}
		else if( px!=null ) {
			ei.x = px[0];
			ei.y = px[1];
			var l = li.level;
			if( !ed.allowOutOfBounds && ( ei.x<0 || ei.y<0 || ei.x>l.pxWid || ei.y>l.pxHei ) )
				throw new CliError('Position [${px.join(",")}] is outside of the level (${l.pxWid} x ${l.pxHei} pixels)');
		}

		// Fields
		var fields = a.optObject("fields");
		if( fields!=null )
			for(name in Reflect.fields(fields)) {
				var fd = findField(ed.fieldDefs, name);
				setField( ei.getFieldInstance(fd,true), ei, Reflect.field(fields,name) );
			}

		if( touchedEntities.indexOf(ei)<0 )
			touchedEntities.push(ei);
		cp.markDirty(li.level);
	}

	function addEntity(a:OpArgs) {
		var l = cp.getLevel( a.string("level") );
		var name = a.string("entity");
		var ed = Lambda.find(project.defs.entities, ed->ed.identifier==name);
		if( ed==null )
			throw CliError.unknown("entity", name, project.defs.entities.map(ed->ed.identifier));

		var li = pickEntityLayer(l, a.optString("layer"), ed);
		if( !isAllowedInLayer(li,ed) )
			throw new CliError('Layer "${li.def.identifier}" does not accept entity "$name" because of its tags');

		if( ed.maxCount>0 && project.getAllEntitiesFromLimitScope(li, ed, ed.limitScope).length>=ed.maxCount )
			throw new CliError('Limit reached: only ${ed.maxCount} "$name" allowed (${ed.limitScope}). Update or delete the existing one.');

		var ei = li.createEntityInstance(ed);
		ei.tidy(project, li); // creates field instances

		var ref = a.optString("ref");
		if( ref!=null ) {
			if( refs.exists(ref) )
				throw new CliError('"ref" name "$ref" is already used');
			refs.set(ref, ei);
		}
		readEntityProps(ei, a, true);
		return entityResult("addEntity", ei);
	}

	function updateEntity(a:OpArgs) {
		var ei = readTargetEntity(a);
		readEntityProps(ei, a, false);
		return entityResult("updateEntity", ei);
	}

	function deleteEntity(a:OpArgs) {
		var ei = readTargetEntity(a);
		var result = entityResult("deleteEntity", ei);
		cp.markDirty(ei._li.level);
		forgetEntity(ei);
		ei._li.entityInstances.remove(ei);
		return result;
	}


	/* FIELDS *****************************************************************/

	static function findField(all:Array<data.def.FieldDef>, name:String) : data.def.FieldDef {
		for(fd in all)
			if( fd.identifier==name )
				return fd;
		throw CliError.unknown("field", name, all.map(fd->fd.identifier));
	}

	/** Set a field from a JSON value. Null restores the default value. `ei` is null for level fields. **/
	function setField(fi:FieldInstance, ei:Null<EntityInstance>, value:Dynamic) {
		var fd = fi.def;
		var isRef = fd.type.equals(F_EntityRef);
		if( isRef )
			clearEntityRefs(fi, ei);

		if( !fd.isArray ) {
			if( isRef && value==null )
				fi.parseValue(0, null);
			else
				setValue(fi, ei, 0, value);
			return;
		}

		if( value!=null && !Std.isOfType(value,Array) )
			throw new CliError('Field "${fd.identifier}" must be an array');
		var values : Array<Dynamic> = value==null ? [] : value;
		if( fd.arrayMinLength!=null && values.length<fd.arrayMinLength || fd.arrayMaxLength!=null && values.length>fd.arrayMaxLength )
			throw new CliError('Field "${fd.identifier}" has an invalid number of values: ${values.length} (min=${fd.arrayMinLength}, max=${fd.arrayMaxLength})');
		fi.clearValue();
		for(i in 0...values.length) {
			fi.addArrayValue();
			setValue(fi, ei, i, values[i]);
		}
	}

	/** Properly unlink existing references, as they may be symmetrical **/
	function clearEntityRefs(fi:FieldInstance, ei:Null<EntityInstance>) {
		if( ei==null )
			return;
		for(i in 0...fi.getArrayLength()) {
			var target = fi.getEntityRefInstance(i);
			if( target==null )
				continue;
			cp.markDirty(target._li.level);
			fi.removeSymmetricalEntityRef(i, ei, false);
			project.unregisterReverseIidRef(ei, target);
		}
	}

	function setValue(fi:FieldInstance, ei:Null<EntityInstance>, idx:Int, v:Dynamic) {
		if( v==null ) {
			fi.parseValue(idx, null);
			return;
		}

		var fd = fi.def;
		function _expect(ok:Bool, what:String) {
			if( !ok )
				throw new CliError('Field "${fd.identifier}" expects $what, not ${haxe.Json.stringify(v)}');
		}
		function _warnIfChanged(stored:Dynamic) {
			if( stored!=v )
				Cli.warn('Field "${fd.identifier}": ${haxe.Json.stringify(v)} was changed to ${haxe.Json.stringify(stored)} to fit its settings');
		}

		switch fd.type {
			case F_Int:
				_expect( Std.isOfType(v,Int), "a whole number" );
				fi.parseValue(idx, Std.string(v));
				_warnIfChanged( fi.getInt(idx) );

			case F_Float:
				_expect( Std.isOfType(v,Float), "a number" );
				fi.parseValue(idx, Std.string(v));
				_warnIfChanged( fi.getFloat(idx) );

			case F_Bool:
				_expect( Std.isOfType(v,Bool), "true or false" );
				fi.parseValue(idx, v ? "true" : "false");

			case F_String, F_Path:
				_expect( Std.isOfType(v,String), "a string" );
				fi.parseValue(idx, v);
				_warnIfChanged( fd.type.equals(F_Path) ? fi.getFilePath(idx) : fi.getString(idx) );

			case F_Text:
				_expect( Std.isOfType(v,String), "a string" );
				fi.parseValue( idx, data.JsonTools.escapeString(v) );

			case F_Color:
				_expect( Std.isOfType(v,String), 'a color like "#ff8800"' );
				parseColor(v);
				fi.parseValue(idx, v);

			case F_Enum(enumUid):
				var values = project.defs.getEnumDef(enumUid).values.map( ev->ev.id );
				if( values.indexOf(v)<0 )
					throw CliError.unknown('value for field "${fd.identifier}"', v, values);
				fi.parseValue(idx, v);

			case F_Point:
				var pt = OpArgs.checkInts(v, 2, 'Field "${fd.identifier}" (cell coordinates)');
				fi.parseValue(idx, pt.join(Const.POINT_SEPARATOR));

			case F_Tile:
				var r = OpArgs.checkInts(v, 4, 'Field "${fd.identifier}" ([x, y, width, height] in tileset pixels)');
				fi.parseValue(idx, r.join(","));

			case F_EntityRef:
				_expect( Std.isOfType(v,String), 'an entity IID or a "ref" name' );
				if( ei==null )
					throw new CliError('Field "${fd.identifier}": entity references are not supported in levels');
				var target = findEntity(v);
				if( !fd.acceptsEntityRefTo(ei, target.def, target._li.level) )
					throw new CliError('Field "${fd.identifier}" cannot reference ${target.def.identifier} in level "${target._li.level.identifier}" (allowed: ${fd.allowedRefs}'
						+ (fd.allowOutOfLevelRef ? "" : ", same level only") + ")");
				// The target may have been linked to another entity
				for(other in project.getEntityInstancesReferingTo(target))
					cp.markDirty(other._li.level);
				cp.markDirty(target._li.level);
				fi.setEntityRefTo(idx, ei, target);
		}
	}
}
