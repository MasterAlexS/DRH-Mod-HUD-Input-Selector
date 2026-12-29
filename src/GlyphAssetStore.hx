package mods.hud_input_selector;

import brain.assetRepository.AssetLoadingComponent;
import brain.assetRepository.ImageAsset;
import brain.logger.Logger;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import starling.textures.Texture;

/**
 * Shared cache and lifecycle manager for glyph BitmapData and Starling Textures.
 * Prevents per-rebuild GPU/RAM leaks and invalidates GPU textures cleanly on Context3D recreation.
 */
class GlyphAssetStore {
	var colorBitmaps:Map<String, BitmapData> = new Map();
	var grayBitmaps:Map<String, BitmapData> = new Map();
	var colorTextures:Map<String, Texture> = new Map();
	var grayTextures:Map<String, Texture> = new Map();
	var failedPaths:Map<String, Bool> = new Map();
	var inFlightBitmaps:Map<String, Array<Null<BitmapData>->Void>> = new Map();
	var disposed:Bool = false;

	public function new() {}

	public function hasFailedPath(path:String):Bool {
		return path == null || path == "" || failedPaths.exists(path);
	}

	public function clearFailedPaths():Void {
		failedPaths = new Map();
	}

	public function loadBitmap(assetLoader:Null<AssetLoadingComponent>, path:String, callback:Null<BitmapData>->Void):Void {
		if (disposed || path == null || path == "" || failedPaths.exists(path)) {
			if (callback != null) {
				callback(null);
			}
			return;
		}

		var cached = colorBitmaps.get(path);
		if (cached != null) {
			if (callback != null) {
				callback(cached);
			}
			return;
		}

		if (assetLoader == null) {
			if (callback != null) {
				callback(null);
			}
			return;
		}

		var waiters = inFlightBitmaps.get(path);
		if (waiters != null) {
			if (callback != null) {
				waiters.push(callback);
			}
			return;
		}

		waiters = callback != null ? [callback] : [];
		inFlightBitmaps.set(path, waiters);

		try {
			assetLoader.getImageAsset(path, function(asset:ImageAsset) {
				var pending = inFlightBitmaps.get(path);
				inFlightBitmaps.remove(path);

				if (disposed) {
					return;
				}

				var resultBmd:Null<BitmapData> = colorBitmaps.get(path);
				if (resultBmd == null && asset != null && asset.image != null && asset.image.bitmapData != null) {
					try {
						resultBmd = asset.image.bitmapData.clone();
						colorBitmaps.set(path, resultBmd);
					} catch (e:Dynamic) {
						Logger.warn("hud_input_selector: failed to clone bitmap for " + path + ": " + Std.string(e));
						failedPaths.set(path, true);
						resultBmd = null;
					}
				} else if (resultBmd == null) {
					failedPaths.set(path, true);
				}

				if (pending != null) {
					for (cb in pending) {
						if (cb != null) {
							cb(resultBmd);
						}
					}
				}
			}, function(?err:Dynamic) {
				var pending = inFlightBitmaps.get(path);
				inFlightBitmaps.remove(path);
				failedPaths.set(path, true);
				Logger.warn("hud_input_selector: failed loading glyph " + path + ": " + Std.string(err));
				if (!disposed && pending != null) {
					for (cb in pending) {
						if (cb != null) {
							cb(null);
						}
					}
				}
			}, false);
		} catch (e:Dynamic) {
			var pending = inFlightBitmaps.get(path);
			inFlightBitmaps.remove(path);
			failedPaths.set(path, true);
			Logger.warn("hud_input_selector: getImageAsset threw for " + path + ": " + Std.string(e));
			if (pending != null) {
				for (cb in pending) {
					if (cb != null) {
						cb(null);
					}
				}
			}
		}
	}

	public function getStarlingTexture(assetLoader:Null<AssetLoadingComponent>, path:String, grayscale:Bool, callback:Null<Texture>->Void):Void {
		if (disposed || path == null || path == "" || failedPaths.exists(path)) {
			if (callback != null) {
				callback(null);
			}
			return;
		}

		var texMap = grayscale ? grayTextures : colorTextures;
		var cachedTex = texMap.get(path);
		if (cachedTex != null) {
			if (callback != null) {
				callback(cachedTex);
			}
			return;
		}

		loadBitmap(assetLoader, path, function(colorBmd:Null<BitmapData>) {
			if (disposed || colorBmd == null) {
				if (callback != null) {
					callback(null);
				}
				return;
			}

			var existing = texMap.get(path);
			if (existing != null) {
				if (callback != null) {
					callback(existing);
				}
				return;
			}

			var sourceBmd = grayscale ? getOrCreateGrayBitmap(path, colorBmd) : colorBmd;
			if (sourceBmd == null) {
				if (callback != null) {
					callback(null);
				}
				return;
			}

			try {
				var tex = Texture.fromBitmapData(sourceBmd, false, false);
				if (tex != null) {
					texMap.set(path, tex);
				}
				if (callback != null) {
					callback(tex);
				}
			} catch (e:Dynamic) {
				Logger.warn("hud_input_selector: Texture.fromBitmapData failed for " + path + ": " + Std.string(e));
				if (callback != null) {
					callback(null);
				}
			}
		});
	}

	public function createFlashBitmap(bmd:BitmapData):Bitmap {
		var bmp = new Bitmap(bmd);
		bmp.smoothing = true;
		return bmp;
	}

	public function detachFlashBitmap(bmp:Null<Bitmap>):Void {
		if (bmp == null) {
			return;
		}
		// Never dispose shared cached BitmapData when removing individual display objects.
		bmp.bitmapData = null;
		if (bmp.parent != null) {
			bmp.parent.removeChild(bmp);
		}
	}

	public function invalidateTextures():Void {
		disposeTextureMap(colorTextures);
		disposeTextureMap(grayTextures);
		colorTextures = new Map();
		grayTextures = new Map();
	}

	public function dispose():Void {
		disposed = true;
		invalidateTextures();
		disposeBitmapMap(colorBitmaps);
		disposeBitmapMap(grayBitmaps);
		colorBitmaps = new Map();
		grayBitmaps = new Map();
		failedPaths = new Map();
		inFlightBitmaps = new Map();
	}

	function getOrCreateGrayBitmap(path:String, colorBmd:BitmapData):Null<BitmapData> {
		var existing = grayBitmaps.get(path);
		if (existing != null) {
			return existing;
		}
		try {
			var w = colorBmd.width;
			var h = colorBmd.height;
			var out = new BitmapData(w, h, true, 0);
			colorBmd.lock();
			out.lock();
			for (y in 0...h) {
				for (x in 0...w) {
					var px = colorBmd.getPixel32(x, y);
					var a = (px >>> 24) & 0xFF;
					if (a == 0) {
						continue;
					}
					var r = (px >>> 16) & 0xFF;
					var g = (px >>> 8) & 0xFF;
					var b = px & 0xFF;
					var l = Std.int(0.2126 * r + 0.7152 * g + 0.0722 * b);
					out.setPixel32(x, y, (a << 24) | (l << 16) | (l << 8) | l);
				}
			}
			out.unlock();
			colorBmd.unlock();
			grayBitmaps.set(path, out);
			return out;
		} catch (e:Dynamic) {
			Logger.warn("hud_input_selector: grayscale conversion failed for " + path + ": " + Std.string(e));
			return colorBmd;
		}
	}

	static function disposeTextureMap(map:Map<String, Texture>):Void {
		for (tex in map) {
			if (tex != null) {
				try {
					tex.dispose();
				} catch (e:Dynamic) {
					Logger.warn("hud_input_selector: failed to dispose Starling texture: " + Std.string(e));
				}
			}
		}
	}

	static function disposeBitmapMap(map:Map<String, BitmapData>):Void {
		for (bmd in map) {
			if (bmd != null) {
				try {
					bmd.dispose();
				} catch (e:Dynamic) {
					Logger.warn("hud_input_selector: failed to dispose BitmapData: " + Std.string(e));
				}
			}
		}
	}
}
