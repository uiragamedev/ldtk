import data.inst.EntityInstance;
import data.inst.LayerInstance;

/** Read-only descriptions of a project. **/
class Inspect {
	static var CHARS = "123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

	public static function project(cp:CliProject) : Dynamic {
		var p = cp.project;
		return {
			jsonVersion: p.jsonVersion,
			identifierStyle: p.identifierStyle.getName(),
			externalLevels: p.externalLevels,
			worlds: p.worlds.map( w->{
				identifier: w.identifier,
				iid: w.iid,
				layout: w.worldLayout.getName(),
				worldGrid: w.worldLayout==GridVania ? [w.worldGridWidth, w.worldGridHeight] : null,
				defaultLevelSize: [w.defaultLevelWidth, w.defaultLevelHeight],
			}),
			layers: p.defs.layers.map( ld->{
				identifier: ld.identifier,
				type: ld.type.getName(),
				gridSize: ld.gridSize,
				intGridValues: ld.type!=IntGrid ? null : ld.getAllIntGridValues().map( iv->{ value:iv.value, identifier:iv.identifier } ),
				hasAutoRules: ld.hasAnyActiveRule(),
				autoSourceLayer: ld.autoSourceLd==null ? null : ld.autoSourceLd.identifier,
				tileset: ld.tilesetDefUid==null ? null : p.defs.getTilesetDef(ld.tilesetDefUid).identifier,
				requiredTags: ld.requiredTags.toArray(),
				excludedTags: ld.excludedTags.toArray(),
			}),
			entities: p.defs.entities.map( ed->{
				identifier: ed.identifier,
				doc: ed.doc,
				size: [ed.width, ed.height],
				pivot: [ed.pivotX, ed.pivotY],
				resizable: [ed.resizableX, ed.resizableY],
				tags: ed.tags.toArray(),
				limit: ed.maxCount<=0 ? null : { count:ed.maxCount, scope:ed.limitScope.getName() },
				fields: ed.fieldDefs.map(field),
			}),
			levelFields: p.defs.levelFields.map(field),
			tilesets: p.defs.tilesets.map( td->{
				identifier: td.identifier,
				path: td.relPath,
				tileSize: td.tileGridSize,
				size: [td.cWid, td.cHei],
			}),
			levels: cp.getAllLevels().map(levelSummary),
		}
	}

	static function field(fd:data.def.FieldDef) : Dynamic {
		var ed = fd.getEnumDefinition();
		var target = fd.allowedRefsEntityUid==null ? null : @:privateAccess fd._project.defs.getEntityDef(fd.allowedRefsEntityUid);
		return {
			identifier: fd.identifier,
			doc: fd.doc,
			type: fd.getJsonTypeString(),
			canBeNull: fd.canBeNull,
			defaultValue: ed!=null ? fd.getEnumDefault() : fd.isArray ? null : fd.getDefault(),
			min: fd.min,
			max: fd.max,
			arrayLength: fd.isArray ? [fd.arrayMinLength, fd.arrayMaxLength] : null,
			enumValues: ed==null ? null : ed.values.map( ev->ev.id ),
			reference: !fd.type.equals(F_EntityRef) ? null : {
				allowed: fd.allowedRefs.getName(),
				entity: target==null ? null : target.identifier,
				tags: fd.allowedRefTags.toArray(),
				otherLevels: fd.allowOutOfLevelRef,
				symmetrical: fd.symmetricalRef,
			},
		}
	}

	static function levelSummary(l:data.Level) : Dynamic {
		return {
			identifier: l.identifier,
			iid: l.iid,
			world: l._world.identifier,
			x: l.worldX,
			y: l.worldY,
			depth: l.worldDepth,
			width: l.pxWid,
			height: l.pxHei,
			entityCount: Lambda.fold( l.layerInstances, (li,n)->n+li.entityInstances.length, 0 ),
		}
	}

	public static function level(cp:CliProject, l:data.Level) : Dynamic {
		var fields = {};
		for(fd in cp.project.defs.levelFields)
			Reflect.setField( fields, fd.identifier, l.getFieldInstance(fd,true).getFullJsonValue() );
		var o = levelSummary(l);
		o.fields = fields;
		o.layers = l.layerInstances.map( li->{ identifier:li.def.identifier, type:li.def.type.getName(), cells:[li.cWid, li.cHei], isEmpty:li.def.type!=AutoLayer && isEmpty(li) } );
		o.entities = [ for(li in l.layerInstances) for(ei in li.entityInstances) entity(li,ei) ];
		return { level:o };
	}

	static function isEmpty(li:LayerInstance) {
		for(cy in 0...li.cHei)
		for(cx in 0...li.cWid)
			if( li.hasAnyGridValue(cx,cy) )
				return false;
		return li.entityInstances.length==0;
	}

	static function entity(li:LayerInstance, ei:EntityInstance) : Dynamic {
		var fields = {};
		for(fd in ei.def.fieldDefs)
			Reflect.setField( fields, fd.identifier, ei.getFieldInstance(fd,true).getFullJsonValue() );
		return {
			entity: ei.def.identifier,
			iid: ei.iid,
			layer: li.def.identifier,
			cell: [ ei.getCx(li.def), ei.getCy(li.def) ],
			px: [ ei.x, ei.y ],
			size: [ ei.width, ei.height ],
			fields: fields,
		}
	}


	/* TEXT *******************************************************************/

	public static function renderText(cp:CliProject, l:data.Level, layerId:Null<String>) : String {
		var out = ['Level ${l.identifier}: ${l.pxWid} x ${l.pxHei} px, at ${l.worldX},${l.worldY}, depth ${l.worldDepth}'];
		var layers = layerId!=null ? [ cp.getLayer(l,layerId) ] : l.layerInstances;
		for(li in layers) {
			if( layerId==null && li.def.type==AutoLayer )
				continue; // generated from other layers
			out.push("");
			out.push('${li.def.identifier} (${li.def.type.getName()}, ${li.cWid} x ${li.cHei} cells of ${li.def.gridSize} px)');
			switch li.def.type {
				case IntGrid:
					var chars = new Map();
					var all = li.def.getAllIntGridValues();
					// Single digit values are printed as they are
					for(iv in all)
						if( iv.value<=9 )
							chars.set(iv.value, Std.string(iv.value));
					var idx = 9;
					for(iv in all)
						if( iv.value>9 )
							chars.set(iv.value, idx<CHARS.length ? CHARS.charAt(idx++) : "?");
					grid( out, li, (cx,cy)->{
						var v = li.getIntGrid(cx,cy);
						return v==0 ? "." : chars.exists(v) ? chars.get(v) : "?";
					});
					out.push( "Legend: . = empty" + all.map( iv->', ${chars.get(iv.value)} = ' + (iv.identifier==null ? "value "+iv.value : iv.identifier) ).join("") );

				case Tiles:
					grid( out, li, (cx,cy)->li.hasAnyGridTile(cx,cy) ? "#" : "." );
					out.push("Legend: . = empty, # = tile");

				case AutoLayer:
					var used = new Map();
					if( li.autoTilesCache!=null )
						for(cells in li.autoTilesCache)
						for(c in cells.keyValueIterator())
							if( c.value.length>0 )
								used.set(c.key, true);
					grid( out, li, (cx,cy)->used.exists(li.coordId(cx,cy)) ? "#" : "." );
					out.push("Legend: . = empty, # = generated tile");

				case Entities:
					var at = new Map();
					var lines = [];
					for(i in 0...li.entityInstances.length) {
						var ei = li.entityInstances[i];
						var c = i<CHARS.length ? CHARS.charAt(i) : "?";
						var cx = ei.getCx(li.def);
						var cy = ei.getCy(li.def);
						at.set( li.coordId(cx,cy), at.exists(li.coordId(cx,cy)) ? "*" : c );
						lines.push('  $c = ${ei.def.identifier} at [$cx,$cy] ${ei.width}x${ei.height} ${ei.iid}');
					}
					if( lines.length==0 )
						out.push("  (no entity)");
					else {
						grid( out, li, (cx,cy)->at.exists(li.coordId(cx,cy)) ? at.get(li.coordId(cx,cy)) : "." );
						out.push("Legend: . = empty, * = several entities");
						out = out.concat(lines);
					}
			}
		}
		return out.join("\n")+"\n";
	}

	/** Print cells, with column and row numbers **/
	static function grid(out:Array<String>, li:LayerInstance, get:(cx:Int, cy:Int)->String) {
		var tens = "     ";
		var units = "     ";
		for(cx in 0...li.cWid) {
			tens += cx%10==0 ? Std.string(Std.int(cx/10)%10) : " ";
			units += Std.string(cx%10);
		}
		out.push(tens);
		out.push(units);
		for(cy in 0...li.cHei) {
			var row = StringTools.lpad(Std.string(cy), " ", 4)+" ";
			for(cx in 0...li.cWid)
				row += get(cx,cy);
			out.push(row);
		}
	}


	/* VALIDATION *************************************************************/

	public static function validate(cp:CliProject) : Array<String> {
		var out = [];
		for(l in cp.getAllLevels()) {
			for(fi in l.fieldInstances) {
				var err = fi.getFirstErrorInValues(null);
				if( err!=null )
					out.push('Level "${l.identifier}": field "${fi.def.identifier}": $err');
			}
			if( l.bgRelPath!=null && !NT.fileExists( cp.project.makeAbsoluteFilePath(l.bgRelPath) ) )
				out.push('Level "${l.identifier}": background image not found: ${l.bgRelPath}');
			for(li in l.layerInstances)
			for(ei in li.entityInstances) {
				var name = 'Level "${l.identifier}": ${ei.def.identifier} at [${ei.getCx(li.def)},${ei.getCy(li.def)}] (${ei.iid})';
				if( !li.def.isEntityAllowedFromTags(ei) )
					out.push('$name: not allowed in layer "${li.def.identifier}"');
				for(fi in ei.fieldInstances) {
					var err = fi.getFirstErrorInValues(ei);
					if( err!=null )
						out.push('$name: field "${fi.def.identifier}": $err');
				}
			}
		}
		return out;
	}
}
