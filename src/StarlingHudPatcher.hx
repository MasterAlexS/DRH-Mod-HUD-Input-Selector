package mods.hud_input_selector;

import brain.assetRepository.AssetLoadingComponent;
import facade.DBFacade;
import facade.Locale;
import mods.api.Dictionaries;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.MovieClip;
import starling.display.DisplayObject;
import starling.display.DisplayObjectContainer;
import starling.display.Image;
import starling.textures.Texture;
import uI.UIChatLog;
import uI.hud.HudTopRightLayout;
import uI.hud.starlingConverted.ArtDisplay;
import uI.hud.starlingConverted.StarlingChatPrompt;
import uI.hud.starlingConverted.StarlingHud;

/**
 * Patches all prompt sites on DRH StarlingHud using diff-based updates so unchanged
 * glyphs are kept in place without teardown/rebuild churn.
 */
@:access(uI.hud.starlingConverted.StarlingHud)
@:access(uI.hud.starlingConverted.StarlingChatPrompt)
@:access(uI.UIChatLog)
@:access(steamInput.SteamInputManager)
class StarlingHudPatcher {
	static final SLOT_ACTIONS:Array<String> = [
		"attack_weapon_1",
		"attack_weapon_2",
		"attack_weapon_3"
	];

	static final SLOT_LABEL_PATHS:Array<String> = [
		"UI_weapons.weapon_z.label",
		"UI_weapons.weapon_x.label",
		"UI_weapons.weapon_c.label"
	];

	static final CONSUMABLE_ACTIONS:Array<String> = [
		"use_consumable_one",
		"use_consumable_two"
	];

	static final CONSUMABLE_LABEL_PATHS:Array<String> = [
		"consumables_01.label",
		"consumables_02.label"
	];

	static final BUSTER_ACTIVE_TEXT_PATHS:Array<String> = [
		"UI_buster_active.buster_activated.up.db_pressbutton_text",
		"UI_buster_active.buster_activated.over.mc.db_pressbutton_text"
	];

	static final BUSTER_GLOW_TEXT_PATH = "UI_buster_glow.buster_text.buster_text_label.db_pressbutton_text";

	var modStarlingGlyphs:Map<String, Image> = new Map();
	var modStarlingGlyphPaths:Map<String, String> = new Map();
	var modStarlingGlyphGray:Map<String, Bool> = new Map();
	var modConsumablePaths:Array<String> = ["", ""];
	var modFlashChatGlyphs:Map<String, Bitmap> = new Map();
	var modFlashChatGlyphPaths:Map<String, String> = new Map();
	var starlingActionTokens:Map<String, Int> = new Map();
	var flashActionTokens:Map<String, Int> = new Map();

	var lastHud:Null<StarlingHud> = null;
	var lastView:Dynamic = null;
	var lastGeneration:Int = -1;
	var lastHeroOwner:Dynamic = null;
	var lastVanillaGlyphGeneration:Int = -1;
	var lastBusterHasGlyph:Bool = false;
	var lastStateKey:String = "";
	var lastBindingSig:String = "";
	var lastUseStarlingChat:Bool = false;
	var lastUseOsk:Bool = false;
	var lastConsumable0Enabled:Bool = true;
	var lastConsumable1Enabled:Bool = true;
	var patchGen:Int = 0;
	var tokenSeq:Int = 0;

	public function new() {}

	public static function getLive():Null<StarlingHud> {
		var sHud = StarlingHud.sCurrent;
		if (sHud == null || sHud.mDestroyed || sHud.mView == null) {
			return null;
		}
		return sHud;
	}

	public function needsEnforce(facade:DBFacade, sHud:StarlingHud, stateKey:String, bindingSig:String):Bool {
		if (sHud != lastHud || sHud.mView != lastView || cast(sHud.mGeneration, Int) != lastGeneration || sHud.mHeroOwner != lastHeroOwner) {
			return true;
		}
		if (stateKey != lastStateKey || bindingSig != lastBindingSig) {
			return true;
		}
		var useStarlingChat = sHud.mChatPrompt != null && sHud.mChatPrompt.logButton != null;
		var useOsk = facade.steamInputManager != null && facade.steamInputManager.usesSteamOnScreenKeyboard;
		if (useStarlingChat != lastUseStarlingChat || useOsk != lastUseOsk) {
			return true;
		}
		if (sHud.mGlyphTask != null) {
			return true;
		}
		if (lastBusterHasGlyph && sHud.mBusterPromptOffset == 0) {
			return true;
		}
		var vanillaGen:Int = cast sHud.mGlyphGeneration;
		if (vanillaGen != lastVanillaGlyphGeneration) {
			if (
				(sHud.mStarlingGlyphs != null && Dictionaries.keys(sHud.mStarlingGlyphs).length > 0)
				|| (sHud.mGlyphs != null && Dictionaries.keys(sHud.mGlyphs).length > 0)
			) {
				return true;
			}
			lastVanillaGlyphGeneration = vanillaGen;
		}
		return false;
	}

	public function updateConsumableGrayscale(sHud:StarlingHud, store:GlyphAssetStore, assetLoader:Null<AssetLoadingComponent>):Void {
		if (sHud.mConsumables == null || sHud.mConsumables.length == 0) {
			return;
		}
		var c0 = sHud.mConsumables[0].button.enabled;
		var c1 = sHud.mConsumables.length > 1 ? sHud.mConsumables[1].button.enabled : true;
		if (c0 == lastConsumable0Enabled && c1 == lastConsumable1Enabled) {
			return;
		}
		lastConsumable0Enabled = c0;
		lastConsumable1Enabled = c1;
		refreshConsumableImage(sHud, 0, "use_consumable_one", !c0, store, assetLoader);
		refreshConsumableImage(sHud, 1, "use_consumable_two", !c1, store, assetLoader);
	}

	public function enforce(
		facade:DBFacade,
		sHud:StarlingHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		stateKey:String,
		bindingSig:String
	):Void {
		var viewChanged = (sHud != lastHud || sHud.mView != lastView || cast(sHud.mGeneration, Int) != lastGeneration);
		if (viewChanged) {
			removeModOverlays(store, sHud);
		}
		var gen = patchGen;
		var boundsDirty = false;

		if (sHud.mGlyphTask != null) {
			sHud.mGlyphTask.destroy();
			sHud.mGlyphTask = null;
		}

		if (
			(sHud.mStarlingGlyphs != null && Dictionaries.keys(sHud.mStarlingGlyphs).length > 0)
			|| (sHud.mGlyphs != null && Dictionaries.keys(sHud.mGlyphs).length > 0)
		) {
			sHud.clearGlyphs();
		}
		lastVanillaGlyphGeneration = cast sHud.mGlyphGeneration;

		// Weapons
		if (sHud.mWeapons != null) {
			var count = Std.int(Math.min(sHud.mWeapons.length, SLOT_ACTIONS.length));
			for (i in 0...count) {
				var action = SLOT_ACTIONS[i];
				var labelPath = SLOT_LABEL_PATHS[i];
				var owner = sHud.mWeapons[i].button != null ? sHud.mWeapons[i].button.root : null;
				var path = catalog.resolveActionPath(facade, config, resolvedDevice, action);
				if (path != "" && !store.hasFailedPath(path) && owner != null) {
					sHud.visible(labelPath, false);
					placeStarlingGlyph(sHud, action, owner, path, 13, -50, 25, 25, false, gen, store, assetLoader);
				} else {
					if (clearStarlingGlyph(action)) {
						boundsDirty = true;
					}
					sHud.visible(labelPath, true);
					sHud.text(labelPath, BindingResolver.getActionDisplayName(facade, action, config.buttonsUsed), true);
				}
			}
		}

		// Consumables
		modConsumablePaths = ["", ""];
		if (sHud.mConsumables != null) {
			var count = Std.int(Math.min(sHud.mConsumables.length, CONSUMABLE_ACTIONS.length));
			for (i in 0...count) {
				var action = CONSUMABLE_ACTIONS[i];
				var labelPath = CONSUMABLE_LABEL_PATHS[i];
				var btn = sHud.mConsumables[i].button;
				var owner = btn != null ? btn.root : null;
				var disabled = btn != null ? !btn.enabled : false;
				var path = catalog.resolveActionPath(facade, config, resolvedDevice, action);
				if (path != "" && !store.hasFailedPath(path) && owner != null) {
					modConsumablePaths[i] = path;
					sHud.visible(labelPath, false);
					placeStarlingGlyph(sHud, action, owner, path, 13, -50, 25, 25, disabled, gen, store, assetLoader);
				} else {
					if (clearStarlingGlyph(action)) {
						boundsDirty = true;
					}
					sHud.visible(labelPath, true);
					sHud.text(labelPath, BindingResolver.getActionDisplayName(facade, action, config.buttonsUsed), true);
				}
			}
		}

		// Dungeon Buster
		var busterHasGlyph = enforceBuster(facade, sHud, config, catalog, store, assetLoader, resolvedDevice, gen);
		if (!busterHasGlyph && clearStarlingGlyph("use_dungeon_buster")) {
			boundsDirty = true;
		}

		// Top-Right Close [X] & Options Gear
		if (enforceTopRight(facade, sHud, config, catalog, store, assetLoader, resolvedDevice, gen)) {
			boundsDirty = true;
		}

		// Chat Log & Steam OSK Send + Placeholder
		if (enforceChat(facade, sHud, config, catalog, store, assetLoader, resolvedDevice, gen)) {
			boundsDirty = true;
		}

		if (boundsDirty || viewChanged) {
			sHud.invalidateBounds();
		}

		lastHud = sHud;
		lastView = sHud.mView;
		lastGeneration = cast sHud.mGeneration;
		lastHeroOwner = sHud.mHeroOwner;
		lastBusterHasGlyph = busterHasGlyph;
		lastStateKey = stateKey;
		lastBindingSig = bindingSig;
		lastUseStarlingChat = sHud.mChatPrompt != null && sHud.mChatPrompt.logButton != null;
		lastUseOsk = facade.steamInputManager != null && facade.steamInputManager.usesSteamOnScreenKeyboard;
		lastConsumable0Enabled = (sHud.mConsumables != null && sHud.mConsumables.length > 0) ? sHud.mConsumables[0].button.enabled : true;
		lastConsumable1Enabled = (sHud.mConsumables != null && sHud.mConsumables.length > 1) ? sHud.mConsumables[1].button.enabled : true;
	}

	public function invalidateTracking():Void {
		lastHud = null;
		lastView = null;
		lastGeneration = -1;
		lastHeroOwner = null;
		lastVanillaGlyphGeneration = -1;
		lastBusterHasGlyph = false;
	}

	public function cleanup(store:GlyphAssetStore, ?sHud:Null<StarlingHud>):Void {
		var targetHud = sHud != null ? sHud : getLive();
		removeModOverlays(store, targetHud);
		invalidateTracking();
	}

	function enforceBuster(
		facade:DBFacade,
		sHud:StarlingHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Bool {
		var action = "use_dungeon_buster";
		var path = catalog.resolveActionPath(facade, config, resolvedDevice, action);
		var busterOwner = sHud.node("UI_buster_active.buster_activated");
		var hasGlyph = path != "" && !store.hasFailedPath(path) && busterOwner != null;

		if (hasGlyph) {
			placeStarlingGlyph(sHud, action, busterOwner, path, 8, -8, 25, 25, false, gen, store, assetLoader);
			sHud.mBusterPromptOffset = -5;
			var pressTxt = Locale.getString("PRESS_BUSTER_BUTTON_CONTROLLER");
			for (p in BUSTER_ACTIVE_TEXT_PATHS) {
				var n = sHud.node(p);
				if (n != null && Std.isOfType(n, ArtDisplay)) {
					cast(n, ArtDisplay).setHudOffset(-5, 0);
				}
				sHud.text(p, pressTxt, true);
			}
			var glowNode = sHud.node(BUSTER_GLOW_TEXT_PATH);
			if (glowNode != null && Std.isOfType(glowNode, ArtDisplay)) {
				cast(glowNode, ArtDisplay).setHudOffset(0, 0);
			}
			sHud.text(BUSTER_GLOW_TEXT_PATH, pressTxt, true);
		} else {
			sHud.mBusterPromptOffset = 0;
			var keyText = Locale.getString("PRESS_BUSTER_BUTTON_KEYBOARD")
				+ BindingResolver.getActionDisplayName(facade, action, config.buttonsUsed);
			for (p in BUSTER_ACTIVE_TEXT_PATHS) {
				var n = sHud.node(p);
				if (n != null && Std.isOfType(n, ArtDisplay)) {
					cast(n, ArtDisplay).setHudOffset(0, 0);
				}
				sHud.text(p, keyText, true);
			}
			var glowNode = sHud.node(BUSTER_GLOW_TEXT_PATH);
			if (glowNode != null && Std.isOfType(glowNode, ArtDisplay)) {
				cast(glowNode, ArtDisplay).setHudOffset(0, 0);
			}
			sHud.text(BUSTER_GLOW_TEXT_PATH, keyText, true);
		}
		return hasGlyph;
	}

	function enforceTopRight(
		facade:DBFacade,
		sHud:StarlingHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Bool {
		var boundsDirty = false;
		var closeNode = sHud.node("close");
		var closePath = closeNode != null ? catalog.resolveActionPath(facade, config, resolvedDevice, "toggle_menu") : "";
		if (closeNode != null && closePath != "" && !store.hasFailedPath(closePath)) {
			var pos = HudTopRightLayout.glyphPosition(false, closeNode.scaleX, closeNode.scaleY);
			var sz = HudTopRightLayout.glyphSize(closeNode.scaleX, closeNode.scaleY);
			placeStarlingGlyph(sHud, "toggle_menu", closeNode, closePath, pos.x, pos.y, sz.x, sz.y, false, gen, store, assetLoader);
		} else if (clearStarlingGlyph("toggle_menu")) {
			boundsDirty = true;
		}

		var gearNode = sHud.mOptionsView != null ? sHud.mOptionsView.root : null;
		var gearPath = gearNode != null ? catalog.resolveActionPath(facade, config, resolvedDevice, "open_options_menu") : "";
		if (gearNode != null && gearPath != "" && !store.hasFailedPath(gearPath)) {
			var pos = HudTopRightLayout.glyphPosition(true, gearNode.scaleX, gearNode.scaleY);
			var sz = HudTopRightLayout.glyphSize(gearNode.scaleX, gearNode.scaleY);
			placeStarlingGlyph(sHud, "open_options_menu", gearNode, gearPath, pos.x, pos.y, sz.x, sz.y, false, gen, store, assetLoader);
		} else if (clearStarlingGlyph("open_options_menu")) {
			boundsDirty = true;
		}
		return boundsDirty;
	}

	function enforceChat(
		facade:DBFacade,
		sHud:StarlingHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Bool {
		var boundsDirty = false;
		if (sHud.mChat != null) {
			var wantsPrompt = (resolvedDevice == "kbm");
			if (sHud.mChat.mChatPromptVisible != wantsPrompt) {
				sHud.mChat.setChatPromptVisible(wantsPrompt);
			}
		}
		var useStarlingChat = sHud.mChatPrompt != null && sHud.mChatPrompt.logButton != null;

		var logPath = catalog.resolveActionPath(facade, config, resolvedDevice, "toggle_chat_log");
		if (logPath != "" && !store.hasFailedPath(logPath)) {
			if (useStarlingChat && sHud.mChatPrompt.logButton.root != null) {
				clearFlashChatGlyph("toggle_chat_log", store);
				placeStarlingGlyph(sHud, "toggle_chat_log", sHud.mChatPrompt.logButton.root, logPath, 25, -10, 20, 20, false, gen, store, assetLoader);
			} else if (sHud.mChatClip != null) {
				if (clearStarlingGlyph("toggle_chat_log")) {
					boundsDirty = true;
				}
				var logBtn:MovieClip = ASCompat.coerce((sHud.mChatClip : ASAny).log_btn, MovieClip);
				if (logBtn != null) {
					placeFlashChatGlyph(logBtn, "toggle_chat_log", logPath, 25, -10, 20, 20, gen, store, assetLoader);
				} else {
					clearFlashChatGlyph("toggle_chat_log", store);
				}
			} else {
				if (clearStarlingGlyph("toggle_chat_log")) {
					boundsDirty = true;
				}
				clearFlashChatGlyph("toggle_chat_log", store);
			}
		} else {
			if (clearStarlingGlyph("toggle_chat_log")) {
				boundsDirty = true;
			}
			clearFlashChatGlyph("toggle_chat_log", store);
		}

		var useOsk = resolvedDevice == "controller"
			&& facade.steamInputManager != null
			&& facade.steamInputManager.usesSteamOnScreenKeyboard;
		var sendPath = useOsk ? catalog.resolveActionPath(facade, config, resolvedDevice, "open_chat_keyboard") : "";
		if (sendPath != "" && !store.hasFailedPath(sendPath)) {
			if (useStarlingChat && sHud.mChatPrompt.sendButton != null && sHud.mChatPrompt.sendButton.root != null) {
				clearFlashChatGlyph("open_chat_keyboard", store);
				placeStarlingGlyph(
					sHud,
					"open_chat_keyboard",
					sHud.mChatPrompt.sendButton.root,
					sendPath,
					32,
					-10,
					20,
					20,
					false,
					gen,
					store,
					assetLoader
				);
			} else if (sHud.mChatClip != null) {
				if (clearStarlingGlyph("open_chat_keyboard")) {
					boundsDirty = true;
				}
				var chatBtn:MovieClip = ASCompat.coerce((sHud.mChatClip : ASAny).chat_btn, MovieClip);
				if (chatBtn != null) {
					placeFlashChatGlyph(chatBtn, "open_chat_keyboard", sendPath, 32, -10, 20, 20, gen, store, assetLoader);
				} else {
					clearFlashChatGlyph("open_chat_keyboard", store);
				}
			} else {
				if (clearStarlingGlyph("open_chat_keyboard")) {
					boundsDirty = true;
				}
				clearFlashChatGlyph("open_chat_keyboard", store);
			}
		} else {
			if (clearStarlingGlyph("open_chat_keyboard")) {
				boundsDirty = true;
			}
			clearFlashChatGlyph("open_chat_keyboard", store);
		}
		return boundsDirty;
	}

	function refreshConsumableImage(
		sHud:StarlingHud,
		index:Int,
		action:String,
		grayscale:Bool,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>
	):Void {
		var img = modStarlingGlyphs.get(action);
		var path = index < modConsumablePaths.length ? modConsumablePaths[index] : "";
		if (img == null || path == "" || store.hasFailedPath(path)) {
			return;
		}
		var gen = patchGen;
		var token = bumpStarlingToken(action);
		store.getStarlingTexture(assetLoader, path, grayscale, function(tex:Null<Texture>) {
			if (tex == null || gen != patchGen || starlingActionTokens.get(action) != token || sHud.mDestroyed) {
				return;
			}
			var liveImg = modStarlingGlyphs.get(action);
			if (liveImg != null) {
				liveImg.texture = tex;
				modStarlingGlyphGray.set(action, grayscale);
				sHud.invalidateBounds();
			}
		});
	}

	function placeStarlingGlyph(
		sHud:StarlingHud,
		action:String,
		owner:DisplayObject,
		path:String,
		x:Float,
		y:Float,
		w:Float,
		h:Float,
		grayscale:Bool,
		gen:Int,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>
	):Void {
		var container:DisplayObjectContainer = Std.isOfType(owner, DisplayObjectContainer) ? cast owner : null;
		if (container == null) {
			return;
		}
		var existing = modStarlingGlyphs.get(action);
		if (existing != null && existing.parent == container && modStarlingGlyphPaths.get(action) == path) {
			if (existing.x != x) existing.x = x;
			if (existing.y != y) existing.y = y;
			if (existing.width != w) existing.width = w;
			if (existing.height != h) existing.height = h;
			if (modStarlingGlyphGray.get(action) == grayscale) {
				return;
			}
			var swapToken = bumpStarlingToken(action);
			store.getStarlingTexture(assetLoader, path, grayscale, function(tex:Null<Texture>) {
				if (tex == null || gen != patchGen || starlingActionTokens.get(action) != swapToken || sHud.mDestroyed || sHud.mView == null) {
					return;
				}
				var liveImg = modStarlingGlyphs.get(action);
				if (liveImg != null && liveImg.parent == container) {
					liveImg.texture = tex;
					modStarlingGlyphGray.set(action, grayscale);
					sHud.invalidateBounds();
				}
			});
			return;
		}

		var token = bumpStarlingToken(action);
		store.getStarlingTexture(assetLoader, path, grayscale, function(tex:Null<Texture>) {
			if (tex == null || gen != patchGen || starlingActionTokens.get(action) != token || sHud.mDestroyed || sHud.mView == null) {
				return;
			}
			var prev = modStarlingGlyphs.get(action);
			if (prev != null) {
				prev.removeFromParent(true);
				modStarlingGlyphs.remove(action);
			}
			var img = new Image(tex);
			img.touchable = false;
			img.x = x;
			img.y = y;
			img.width = w;
			img.height = h;
			container.addChild(img);
			modStarlingGlyphs.set(action, img);
			modStarlingGlyphPaths.set(action, path);
			modStarlingGlyphGray.set(action, grayscale);
			sHud.invalidateBounds();
		});
	}

	function placeFlashChatGlyph(
		owner:MovieClip,
		action:String,
		path:String,
		x:Float,
		y:Float,
		w:Float,
		h:Float,
		gen:Int,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>
	):Void {
		var existing = modFlashChatGlyphs.get(action);
		if (existing != null && existing.parent == owner && modFlashChatGlyphPaths.get(action) == path) {
			if (existing.x != x) existing.x = x;
			if (existing.y != y) existing.y = y;
			if (existing.width != w) existing.width = w;
			if (existing.height != h) existing.height = h;
			return;
		}

		var token = bumpFlashToken(action);
		store.loadBitmap(assetLoader, path, function(bmd:Null<BitmapData>) {
			if (bmd == null || gen != patchGen || flashActionTokens.get(action) != token) {
				return;
			}
			var prev = modFlashChatGlyphs.get(action);
			if (prev != null) {
				store.detachFlashBitmap(prev);
				modFlashChatGlyphs.remove(action);
			}
			var bmp = store.createFlashBitmap(bmd);
			bmp.x = x;
			bmp.y = y;
			bmp.width = w;
			bmp.height = h;
			owner.addChild(bmp);
			modFlashChatGlyphs.set(action, bmp);
			modFlashChatGlyphPaths.set(action, path);
		});
	}

	function clearStarlingGlyph(action:String):Bool {
		bumpStarlingToken(action);
		modStarlingGlyphPaths.remove(action);
		modStarlingGlyphGray.remove(action);
		var img = modStarlingGlyphs.get(action);
		if (img != null) {
			img.removeFromParent(true);
			modStarlingGlyphs.remove(action);
			return true;
		}
		return false;
	}

	function clearFlashChatGlyph(action:String, store:GlyphAssetStore):Void {
		bumpFlashToken(action);
		modFlashChatGlyphPaths.remove(action);
		var bmp = modFlashChatGlyphs.get(action);
		if (bmp != null) {
			store.detachFlashBitmap(bmp);
			modFlashChatGlyphs.remove(action);
		}
	}

	function bumpStarlingToken(action:String):Int {
		var token = ++tokenSeq;
		starlingActionTokens.set(action, token);
		return token;
	}

	function bumpFlashToken(action:String):Int {
		var token = ++tokenSeq;
		flashActionTokens.set(action, token);
		return token;
	}

	function removeModOverlays(store:GlyphAssetStore, ?sHud:Null<StarlingHud>):Void {
		patchGen++;
		starlingActionTokens = new Map();
		flashActionTokens = new Map();
		for (img in modStarlingGlyphs) {
			if (img != null) {
				img.removeFromParent(true);
			}
		}
		modStarlingGlyphs = new Map();
		modStarlingGlyphPaths = new Map();
		modStarlingGlyphGray = new Map();

		for (bmp in modFlashChatGlyphs) {
			store.detachFlashBitmap(bmp);
		}
		modFlashChatGlyphs = new Map();
		modFlashChatGlyphPaths = new Map();

		if (sHud != null && !sHud.mDestroyed) {
			sHud.invalidateBounds();
		}
	}
}
