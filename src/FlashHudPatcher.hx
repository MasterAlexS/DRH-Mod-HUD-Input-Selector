package mods.hud_input_selector;

import actor.stateMachine.ActorReviveState;
import brain.assetRepository.AssetLoadingComponent;
import brain.utils.TextUtil;
import collections.IMapIterator;
import distributedObjects.HeroGameObject;
import distributedObjects.HeroGameObjectOwner;
import facade.DBFacade;
import facade.Locale;
import haxe.ds.ObjectMap;
import mods.api.Dictionaries;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.display.MovieClip;
import openfl.text.TextField;
import steamInput.SteamInputManager;
import uI.UIChatLog;
import uI.equipPicker.AvatarEquipElement;
import uI.equipPicker.HeroWithEquipPicker;
import uI.equipPicker.StacksWithEquipPicker;
import uI.hud.HudTopRightLayout;
import uI.hud.UIHud;
import uI.hud.starlingConverted.StarlingHud;
import uI.inventory.EquipItemToSlotPopup;

typedef TrackedFlashGlyph = {
	var owner:DisplayObjectContainer;
	var tag:String;
	var path:String;
	var bitmap:Bitmap;
}

typedef ReviveBaseLayout = {
	var clip:MovieClip;
	var labelBaseX:Float;
}

/**
 * Patches all Flash / DisplayList prompt sites across DRH V20:
 * legacy Flash UIHud, Revive Ally (mKeyBoardInput), Spectate (mHitTabClip),
 * Chat Log scrollbar glyphs (UIChatLog), and Town/Inventory Equip Pickers
 * (HeroWithEquipPicker, StacksWithEquipPicker, EquipItemToSlotPopup).
 */
@:access(uI.hud.UIHud)
@:access(uI.hud.starlingConverted.StarlingHud)
@:access(actor.stateMachine.ActorReviveState)
@:access(uI.UIChatLog)
@:access(uI.equipPicker.HeroWithEquipPicker)
@:access(uI.equipPicker.StacksWithEquipPicker)
@:access(uI.equipPicker.AvatarEquipElement)
@:access(uI.inventory.EquipItemToSlotPopup)
@:access(steamInput.SteamInputManager)
class FlashHudPatcher {
	static final UI_SCAN_LAYERS:Array<Int> = [50, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 105];

	var trackedGlyphs:Array<TrackedFlashGlyph> = [];
	var reviveBaselines:ObjectMap<MovieClip, Float> = new ObjectMap();
	var busterTextBaselines:ObjectMap<TextField, Float> = new ObjectMap();
	var pendingTokens:ObjectMap<DisplayObjectContainer, Map<String, Int>> = new ObjectMap();
	var patchGen:Int = 0;
	var tokenSeq:Int = 0;

	public function new() {}

	public function enforceAll(
		facade:DBFacade,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		includeLegacyHud:Bool
	):Void {
		var gen = patchGen;
		pruneDetachedGlyphs(store);

		if (includeLegacyHud && facade.hud != null && Std.isOfType(facade.hud, UIHud)) {
			enforceLegacyUIHud(facade, cast(facade.hud, UIHud), config, catalog, store, assetLoader, resolvedDevice, gen);
		}

		enforceReviveAndSpectate(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
		enforceChatScrollbars(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
		enforceEquipPickers(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
	}

	public function enforceOverlaysOnly(
		facade:DBFacade,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String
	):Void {
		var gen = patchGen;
		pruneDetachedGlyphs(store);
		enforceReviveAndSpectate(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
		enforceChatScrollbars(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
		enforceEquipPickers(facade, config, catalog, store, assetLoader, resolvedDevice, gen);
	}

	public function cleanup(store:GlyphAssetStore):Void {
		patchGen++;
		pendingTokens = new ObjectMap();
		var i = trackedGlyphs.length - 1;
		while (i >= 0) {
			store.detachFlashBitmap(trackedGlyphs[i].bitmap);
			i--;
		}
		trackedGlyphs = [];
	}

	function enforceLegacyUIHud(
		facade:DBFacade,
		uiHud:UIHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		if (uiHud.mUIRoot == null) {
			return;
		}
		if (uiHud.mInitControllerIconsLater != null) {
			uiHud.mInitControllerIconsLater.destroy();
			uiHud.mInitControllerIconsLater = null;
		}
		UIHud.hideControllerIcons(uiHud.mHudControllerIcons);
		UIHud.hideControllerIcons(uiHud.mExternalControllerIcons);

		var slotButtons:Array<{btn:Dynamic, action:String}> = [
			{btn: uiHud.mWeaponZButton, action: "attack_weapon_1"},
			{btn: uiHud.mWeaponXButton, action: "attack_weapon_2"},
			{btn: uiHud.mWeaponCButton, action: "attack_weapon_3"},
			{btn: uiHud.mConsumable1Button, action: "use_consumable_one"},
			{btn: uiHud.mConsumable2Button, action: "use_consumable_two"}
		];

		for (entry in slotButtons) {
			if (entry.btn == null || entry.btn.root == null) {
				continue;
			}
			var owner:DisplayObjectContainer = Std.isOfType(entry.btn.root, DisplayObjectContainer) ? cast entry.btn.root : null;
			if (owner == null) {
				continue;
			}
			var path = catalog.resolveActionPath(facade, config, resolvedDevice, entry.action);
			if (path != "" && !store.hasFailedPath(path)) {
				if (entry.btn.label != null) {
					entry.btn.label.visible = false;
				}
				placeFlashGlyph(owner, entry.action, path, 13, -50, 25, 25, gen, store, assetLoader);
			} else {
				clearFlashGlyph(owner, entry.action, store);
				if (entry.btn.label != null) {
					entry.btn.label.visible = true;
					entry.btn.label.text = BindingResolver.getActionDisplayName(facade, entry.action, config.buttonsUsed);
				}
			}
		}

		// Legacy Flash Buster
		enforceLegacyBuster(facade, uiHud, config, catalog, store, assetLoader, resolvedDevice, gen);

		// Legacy Close & Options Gear
		if (uiHud.mCloseButton != null && uiHud.mCloseButton.root != null) {
			var closeRoot:DisplayObjectContainer = uiHud.mCloseButton.root;
			var closePath = catalog.resolveActionPath(facade, config, resolvedDevice, "toggle_menu");
			if (closePath != "" && !store.hasFailedPath(closePath)) {
				var pos = HudTopRightLayout.glyphPosition(false, closeRoot.scaleX, closeRoot.scaleY);
				var sz = HudTopRightLayout.glyphSize(closeRoot.scaleX, closeRoot.scaleY);
				placeFlashGlyph(closeRoot, "toggle_menu", closePath, pos.x, pos.y, sz.x, sz.y, gen, store, assetLoader);
			} else {
				clearFlashGlyph(closeRoot, "toggle_menu", store);
			}
		}
		if (uiHud.mOptionsClip != null) {
			var gearPath = catalog.resolveActionPath(facade, config, resolvedDevice, "open_options_menu");
			if (gearPath != "" && !store.hasFailedPath(gearPath)) {
				var pos = HudTopRightLayout.glyphPosition(true, uiHud.mOptionsClip.scaleX, uiHud.mOptionsClip.scaleY);
				var sz = HudTopRightLayout.glyphSize(uiHud.mOptionsClip.scaleX, uiHud.mOptionsClip.scaleY);
				placeFlashGlyph(uiHud.mOptionsClip, "open_options_menu", gearPath, pos.x, pos.y, sz.x, sz.y, gen, store, assetLoader);
			} else {
				clearFlashGlyph(uiHud.mOptionsClip, "open_options_menu", store);
			}
		}

		// Legacy Chat buttons
		if (uiHud.mUIChatLog != null) {
			uiHud.mUIChatLog.setChatPromptVisible(resolvedDevice == "kbm");
		}
		var logBtn:DisplayObjectContainer = ASCompat.coerce((uiHud.mUIRoot : ASAny).UI_chat.log_btn, DisplayObjectContainer);
		if (logBtn != null) {
			var logPath = catalog.resolveActionPath(facade, config, resolvedDevice, "toggle_chat_log");
			if (logPath != "" && !store.hasFailedPath(logPath)) {
				placeFlashGlyph(logBtn, "toggle_chat_log", logPath, 25, -10, 20, 20, gen, store, assetLoader);
			} else {
				clearFlashGlyph(logBtn, "toggle_chat_log", store);
			}
		}
		var chatBtn:DisplayObjectContainer = ASCompat.coerce((uiHud.mUIRoot : ASAny).UI_chat.chat_btn, DisplayObjectContainer);
		if (chatBtn != null) {
			var useOsk = resolvedDevice == "controller"
				&& facade.steamInputManager != null
				&& facade.steamInputManager.usesSteamOnScreenKeyboard;
			var sendPath = useOsk ? catalog.resolveActionPath(facade, config, resolvedDevice, "open_chat_keyboard") : "";
			if (sendPath != "" && !store.hasFailedPath(sendPath)) {
				placeFlashGlyph(chatBtn, "open_chat_keyboard", sendPath, 32, -10, 20, 20, gen, store, assetLoader);
			} else {
				clearFlashGlyph(chatBtn, "open_chat_keyboard", store);
			}
		}
	}

	function enforceLegacyBuster(
		facade:DBFacade,
		uiHud:UIHud,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		var busterActiveRoot:DisplayObjectContainer = ASCompat.coerce((uiHud.mUIRoot : ASAny).UI_buster_active, DisplayObjectContainer);
		if (busterActiveRoot == null) {
			return;
		}
		var busterClip:MovieClip = ASCompat.coerce((busterActiveRoot : ASAny).buster_activated, MovieClip);
		if (busterClip == null) {
			return;
		}

		var path = catalog.resolveActionPath(facade, config, resolvedDevice, "use_dungeon_buster");
		var hasGlyph = path != "" && !store.hasFailedPath(path);
		if (hasGlyph) {
			placeFlashGlyph(busterClip, "use_dungeon_buster", path, 8, -8, 25, 25, gen, store, assetLoader);
		} else {
			clearFlashGlyph(busterClip, "use_dungeon_buster", store);
		}

		var tfUp:TextField = ASCompat.coerce((busterClip : ASAny).up.db_pressbutton_text, TextField);
		var tfOver:TextField = ASCompat.coerce((busterClip : ASAny).over.mc.db_pressbutton_text, TextField);
		var txt = hasGlyph
			? Locale.getString("PRESS_BUSTER_BUTTON_CONTROLLER")
			: (Locale.getString("PRESS_BUSTER_BUTTON_KEYBOARD") + BindingResolver.getActionDisplayName(facade, "use_dungeon_buster", config.buttonsUsed));

		for (tf in [tfUp, tfOver]) {
			if (tf == null) {
				continue;
			}
			var baseX = busterTextBaselines.exists(tf) ? busterTextBaselines.get(tf) : tf.x;
			if (!busterTextBaselines.exists(tf)) {
				busterTextBaselines.set(tf, baseX);
			}
			tf.x = hasGlyph ? (baseX - 5) : baseX;
			TextUtil.setText(tf, txt);
		}
	}

	function enforceReviveAndSpectate(
		facade:DBFacade,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		var reviveClips:Array<MovieClip> = [];
		var spectateClips:Array<MovieClip> = [];

		// 1. Direct state traversal (same path as HudReviveBridge)
		var ownedHero:HeroGameObjectOwner = facade.hud != null ? facade.hud.ownedHero : null;
		if (ownedHero != null) {
			collectActorReviveClips(ownedHero, reviveClips, spectateClips);
			if (ownedHero.distributedDungeonFloor != null && ownedHero.distributedDungeonFloor.remoteHeroes != null) {
				var it = ASCompat.reinterpretAs(ownedHero.distributedDungeonFloor.remoteHeroes.iterator(), IMapIterator);
				while (it != null && it.hasNext()) {
					var remote:HeroGameObject = ASCompat.dynamicAs(it.next(), HeroGameObject);
					if (remote != null) {
						collectActorReviveClips(remote, reviveClips, spectateClips);
					}
				}
			}
		}

		// 2. SceneGraph layer scan fallback (Layer 30 = mKeyBoardInput, Layer 105 = mHitTabClip)
		if (facade.sceneGraphManager != null) {
			var fgLayer = facade.sceneGraphManager.getLayer(30);
			if (fgLayer != null) {
				for (i in 0...fgLayer.numChildren) {
					var ch = fgLayer.getChildAt(i);
					var mc:MovieClip = Std.isOfType(ch, MovieClip) ? cast ch : null;
					if (mc != null && getClipChild(mc, "up") != null && getClipChild(mc, "over") != null && getClipChild(mc, "label") != null) {
						if (reviveClips.indexOf(mc) == -1) {
							reviveClips.push(mc);
						}
					}
				}
			}
			var popupLayer = facade.sceneGraphManager.getLayer(105);
			if (popupLayer != null) {
				for (i in 0...popupLayer.numChildren) {
					var ch = popupLayer.getChildAt(i);
					var mc:MovieClip = Std.isOfType(ch, MovieClip) ? cast ch : null;
					if (mc != null && getClipChild(mc, "tab") != null && getClipChild(mc, "label") != null) {
						if (spectateClips.indexOf(mc) == -1) {
							spectateClips.push(mc);
						}
					}
				}
			}
		}

		if (reviveClips.length == 0 && spectateClips.length == 0) {
			return;
		}

		var path = catalog.resolveActionPath(facade, config, resolvedDevice, "revive_ally");
		var hasGlyph = path != "" && !store.hasFailedPath(path);
		var spectateHasGlyph = (resolvedDevice == "controller") && hasGlyph;

		for (clip in spectateClips) {
			removeVanillaExternalIcons(facade, clip);
			var tabDisp = getClipChild(clip, "tab");
			if (spectateHasGlyph) {
				if (tabDisp != null) {
					tabDisp.visible = false;
				}
				placeFlashGlyph(clip, "spectate", path, 50, -60, 50, 50, gen, store, assetLoader);
			} else {
				clearFlashGlyph(clip, "spectate", store);
				if (tabDisp != null) {
					tabDisp.visible = true;
				}
			}
		}

		for (clip in reviveClips) {
			removeVanillaExternalIcons(facade, clip);
			var upDisp = getClipChild(clip, "up");
			var overDisp = getClipChild(clip, "over");
			var rawLabel = getClipChild(clip, "label");
			var labelTf:TextField = Std.isOfType(rawLabel, TextField) ? cast rawLabel : null;

			if (!reviveBaselines.exists(clip) && labelTf != null) {
				// If DRH spawned it in controller mode, upDisp.scaleX is already 0.8 and labelTf.x was shifted by -15.
				var inferredBaseX = (upDisp != null && upDisp.scaleX < 0.9) ? (labelTf.x + 15) : labelTf.x;
				reviveBaselines.set(clip, inferredBaseX);
			}
			var baseX = reviveBaselines.exists(clip) ? reviveBaselines.get(clip) : (labelTf != null ? labelTf.x : 0);

			if (hasGlyph) {
				if (upDisp != null) upDisp.scaleX = 0.8;
				if (overDisp != null) overDisp.scaleX = 0.8;
				if (labelTf != null) {
					labelTf.x = baseX - 15;
					Locale.setText(labelTf, "REVIVE_TRIGGER_BUTTON_CONTROLLER");
				}
				placeFlashGlyph(clip, "revive_ally", path, 15, 26, 20, 20, gen, store, assetLoader);
			} else {
				clearFlashGlyph(clip, "revive_ally", store);
				if (upDisp != null) upDisp.scaleX = 1.0;
				if (overDisp != null) overDisp.scaleX = 1.0;
				if (labelTf != null) {
					labelTf.x = baseX;
					TextUtil.setText(
						labelTf,
						Locale.getString("REVIVE_TRIGGER_BUTTON") + BindingResolver.getActionDisplayName(facade, "revive_ally", config.buttonsUsed)
					);
				}
			}
		}
	}

	function enforceChatScrollbars(
		facade:DBFacade,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		var chats:Array<UIChatLog> = [];
		var sim = facade.steamInputManager;
		if (sim != null && sim.mChatScrollTargets != null) {
			for (k in Dictionaries.keys(sim.mChatScrollTargets)) {
				if (Std.isOfType(k, UIChatLog)) {
					var c:UIChatLog = cast k;
					if (chats.indexOf(c) == -1) {
						chats.push(c);
					}
				}
			}
		}
		var sHud = StarlingHudPatcher.getLive();
		if (sHud != null && sHud.mChat != null && chats.indexOf(sHud.mChat) == -1) {
			chats.push(sHud.mChat);
		}
		if (facade.hud != null && Std.isOfType(facade.hud, UIHud)) {
			var uHud:UIHud = cast facade.hud;
			if (uHud.mUIChatLog != null && chats.indexOf(uHud.mUIChatLog) == -1) {
				chats.push(uHud.mUIChatLog);
			}
		}

		var useMenuActions = sim != null && sim.isUsingMenuControlsInsteadOfInGameControls;
		var upAction = useMenuActions ? "menu_chat_scroll_up" : "chat_scroll_up";
		var downAction = useMenuActions ? "menu_chat_scroll_down" : "chat_scroll_down";
		var upPath = resolvedDevice == "controller" ? catalog.resolveActionPath(facade, config, resolvedDevice, upAction) : "";
		var downPath = resolvedDevice == "controller" ? catalog.resolveActionPath(facade, config, resolvedDevice, downAction) : "";
		var hasUp = upPath != "" && !store.hasFailedPath(upPath);
		var hasDown = downPath != "" && !store.hasFailedPath(downPath);

		var wantsPrompt = (resolvedDevice == "kbm");
		for (chat in chats) {
			if (chat == null) {
				continue;
			}
			if (chat.mChatPromptVisible != wantsPrompt) {
				chat.setChatPromptVisible(wantsPrompt);
			}
			if (chat.mSlider == null || chat.mSlider.root == null) {
				continue;
			}
			chat.mScrollGlyphGeneration = chat.mScrollGlyphGeneration + 1;
			if (chat.mScrollUpGlyph != null || chat.mScrollDownGlyph != null) {
				chat.removeScrollGlyphs();
			}

			var sliderRoot:DisplayObjectContainer = chat.mSlider.root;
			if (!hasUp) {
				clearFlashGlyph(sliderRoot, "chat_scroll_up", store);
			}
			if (!hasDown) {
				clearFlashGlyph(sliderRoot, "chat_scroll_down", store);
			}

			if (!hasUp && !hasDown) {
				chat.setScrollBarShortened(false);
				continue;
			}

			chat.setScrollBarShortened(true);
			var backDisp:DisplayObject = ASCompat.coerce((sliderRoot : ASAny).back, DisplayObject);
			if (backDisp == null) {
				continue;
			}
			var sx = sliderRoot.scaleX != 0 ? sliderRoot.scaleX : 1.0;
			var sy = sliderRoot.scaleY != 0 ? sliderRoot.scaleY : 1.0;
			var gw = 32 / sx;
			var gh = 32 / sy;
			var gx = backDisp.x + (backDisp.width - gw) / 2;
			var reserve = 20 / sy;

			if (hasUp) {
				var upY = -chat.mHandleAbove - reserve;
				placeFlashGlyph(sliderRoot, "chat_scroll_up", upPath, gx, upY, gw, gh, gen, store, assetLoader);
			}
			if (hasDown) {
				var downY = backDisp.height + chat.mHandleBelow + reserve - gh;
				placeFlashGlyph(sliderRoot, "chat_scroll_down", downPath, gx, downY, gw, gh, gen, store, assetLoader);
			}
		}
	}

	function enforceEquipPickers(
		facade:DBFacade,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		if (facade.sceneGraphManager == null) {
			return;
		}
		var weaponPickers:Array<HeroWithEquipPicker> = [];
		var stackPickers:Array<StacksWithEquipPicker> = [];
		var slotPopups:Array<EquipItemToSlotPopup> = [];

		for (layerId in UI_SCAN_LAYERS) {
			var layer = facade.sceneGraphManager.getLayer(layerId);
			if (layer == null || layer.numChildren == 0) {
				continue;
			}
			collectPickerObjects(layer, 0, weaponPickers, stackPickers, slotPopups);
		}

		var weaponActions = ["attack_weapon_1", "attack_weapon_2", "attack_weapon_3"];
		var stackActions = ["use_consumable_one", "use_consumable_two"];

		for (picker in weaponPickers) {
			if (picker.mGlyphFilePathToControllerIconData != null && Dictionaries.keys(picker.mGlyphFilePathToControllerIconData).length > 0) {
				picker.hideAndUnloadControllerIcons();
			}
			if (picker.mEquipElements == null) {
				continue;
			}
			var count = Std.int(Math.min(picker.mEquipElements.length, weaponActions.length));
			for (i in 0...count) {
				patchEquipElement(facade, picker.mEquipElements[i], weaponActions[i], 25, config, catalog, store, assetLoader, resolvedDevice, gen);
			}
		}

		for (picker in stackPickers) {
			if (picker.mGlyphFilePathToControllerIconData != null && Dictionaries.keys(picker.mGlyphFilePathToControllerIconData).length > 0) {
				picker.hideAndUnloadControllerIcons();
			}
			if (picker.mEquipElements == null) {
				continue;
			}
			var count = Std.int(Math.min(picker.mEquipElements.length, stackActions.length));
			for (i in 0...count) {
				patchEquipElement(facade, picker.mEquipElements[i], stackActions[i], 20, config, catalog, store, assetLoader, resolvedDevice, gen);
			}
		}

		for (popup in slotPopups) {
			var slots = popup.getEquipSlots();
			if (slots == null) {
				continue;
			}
			var acts = popup.mIsConsumable ? stackActions : weaponActions;
			var count = Std.int(Math.min(slots.length, acts.length));
			for (i in 0...count) {
				var slotBtn = slots[i];
				if (slotBtn == null || slotBtn.root == null) {
					continue;
				}
				var action = acts[i];
				stripVanillaEquipPopupBitmaps(slotBtn.root, store);
				var path = catalog.resolveActionPath(facade, config, resolvedDevice, action);
				if (path != "" && !store.hasFailedPath(path)) {
					if (slotBtn.label != null) {
						slotBtn.label.visible = false;
					}
					placeFlashGlyph(slotBtn.root, "equip_popup_" + action, path, 13, -50, 20, 20, gen, store, assetLoader);
				} else {
					clearFlashGlyph(slotBtn.root, "equip_popup_" + action, store);
					if (slotBtn.label != null) {
						slotBtn.label.visible = true;
						slotBtn.label.text = BindingResolver.getActionDisplayName(facade, action, config.buttonsUsed);
					}
				}
			}
		}
	}

	function patchEquipElement(
		facade:DBFacade,
		elem:AvatarEquipElement,
		action:String,
		size:Float,
		config:Config,
		catalog:GlyphCatalog,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>,
		resolvedDevice:String,
		gen:Int
	):Void {
		if (elem == null || elem.root == null) {
			return;
		}
		stripVanillaEquipPopupBitmaps(elem.root, store);
		var path = catalog.resolveActionPath(facade, config, resolvedDevice, action);
		if (path != "" && !store.hasFailedPath(path)) {
			if (elem.label != null) {
				elem.label.visible = false;
			}
			placeFlashGlyph(elem.root, "equip_" + action, path, 13, -50, size, size, gen, store, assetLoader);
		} else {
			clearFlashGlyph(elem.root, "equip_" + action, store);
			var keyText = BindingResolver.getActionDisplayName(facade, action, config.buttonsUsed);
			elem.mKeyLabel = keyText;
			if (elem.label != null) {
				elem.label.visible = true;
				elem.label.text = keyText;
			}
		}
	}

	function stripVanillaEquipPopupBitmaps(slotRoot:DisplayObjectContainer, store:GlyphAssetStore):Void {
		var i = slotRoot.numChildren - 1;
		while (i >= 0) {
			var child = slotRoot.getChildAt(i);
			if (Std.isOfType(child, Bitmap) && !isTrackedBitmap(cast child)) {
				slotRoot.removeChildAt(i);
			}
			i--;
		}
	}

	public function isTrackedBitmap(bmp:Bitmap):Bool {
		for (entry in trackedGlyphs) {
			if (entry.bitmap == bmp) {
				return true;
			}
		}
		return false;
	}

	function collectPickerObjects(
		container:DisplayObjectContainer,
		depth:Int,
		weaponPickers:Array<HeroWithEquipPicker>,
		stackPickers:Array<StacksWithEquipPicker>,
		slotPopups:Array<EquipItemToSlotPopup>
	):Void {
		if (container == null || depth > 6) {
			return;
		}
		var uiObj:Dynamic = ASCompat.getProperty(container, "UIObject");
		if (uiObj != null) {
			if (Std.isOfType(uiObj, HeroWithEquipPicker)) {
				var wp:HeroWithEquipPicker = cast uiObj;
				if (weaponPickers.indexOf(wp) == -1) {
					weaponPickers.push(wp);
				}
			} else if (Std.isOfType(uiObj, StacksWithEquipPicker)) {
				var sp:StacksWithEquipPicker = cast uiObj;
				if (stackPickers.indexOf(sp) == -1) {
					stackPickers.push(sp);
				}
			} else if (Std.isOfType(uiObj, EquipItemToSlotPopup)) {
				var ep:EquipItemToSlotPopup = cast uiObj;
				if (slotPopups.indexOf(ep) == -1) {
					slotPopups.push(ep);
				}
			}
		}
		for (i in 0...container.numChildren) {
			var child = container.getChildAt(i);
			if (Std.isOfType(child, DisplayObjectContainer)) {
				collectPickerObjects(cast child, depth + 1, weaponPickers, stackPickers, slotPopups);
			}
		}
	}

	static function getClipChild(mc:MovieClip, name:String):Null<DisplayObject> {
		if (mc == null) {
			return null;
		}
		var child = mc.getChildByName(name);
		if (child != null) {
			return child;
		}
		var prop:Dynamic = ASCompat.getProperty(mc, name);
		return Std.isOfType(prop, DisplayObject) ? cast prop : null;
	}

	function collectActorReviveClips(hero:HeroGameObject, reviveClips:Array<MovieClip>, spectateClips:Array<MovieClip>):Void {
		if (hero == null || hero.stateMachine == null) {
			return;
		}
		var reviveState:ActorReviveState = ASCompat.dynamicAs(hero.stateMachine.currentState, ActorReviveState);
		if (reviveState == null) {
			return;
		}
		if (reviveState.mKeyBoardInput != null && reviveClips.indexOf(reviveState.mKeyBoardInput) == -1) {
			reviveClips.push(reviveState.mKeyBoardInput);
		}
		if (reviveState.mHitTabClip != null && spectateClips.indexOf(reviveState.mHitTabClip) == -1) {
			spectateClips.push(reviveState.mHitTabClip);
		}
	}

	function removeVanillaExternalIcons(facade:DBFacade, owner:MovieClip):Void {
		if (facade.hud == null) {
			return;
		}
		facade.hud.removeControllerIcons(owner);
	}

	function pruneDetachedGlyphs(store:GlyphAssetStore):Void {
		var i = trackedGlyphs.length - 1;
		while (i >= 0) {
			var entry = trackedGlyphs[i];
			if (entry.owner == null || entry.owner.stage == null || entry.bitmap == null || entry.bitmap.parent != entry.owner) {
				store.detachFlashBitmap(entry.bitmap);
				trackedGlyphs.splice(i, 1);
			}
			i--;
		}
	}

	function bumpSlotToken(owner:DisplayObjectContainer, tag:String):Int {
		var map = pendingTokens.get(owner);
		if (map == null) {
			map = new Map();
			pendingTokens.set(owner, map);
		}
		var token = ++tokenSeq;
		map.set(tag, token);
		return token;
	}

	function getSlotToken(owner:DisplayObjectContainer, tag:String):Int {
		var map = pendingTokens.get(owner);
		if (map == null) {
			return -1;
		}
		var v = map.get(tag);
		return v != null ? v : -1;
	}

	function placeFlashGlyph(
		owner:DisplayObjectContainer,
		tag:String,
		path:String,
		x:Float,
		y:Float,
		w:Float,
		h:Float,
		gen:Int,
		store:GlyphAssetStore,
		assetLoader:Null<AssetLoadingComponent>
	):Void {
		for (entry in trackedGlyphs) {
			if (entry.owner == owner && entry.tag == tag && entry.path == path && entry.bitmap != null && entry.bitmap.parent == owner) {
				if (entry.bitmap.x != x) entry.bitmap.x = x;
				if (entry.bitmap.y != y) entry.bitmap.y = y;
				if (entry.bitmap.width != w) entry.bitmap.width = w;
				if (entry.bitmap.height != h) entry.bitmap.height = h;
				return;
			}
		}

		var token = bumpSlotToken(owner, tag);
		store.loadBitmap(assetLoader, path, function(bmd:Null<BitmapData>) {
			if (bmd == null || gen != patchGen || getSlotToken(owner, tag) != token || owner.stage == null) {
				return;
			}
			detachTrackedGlyph(owner, tag, store);
			var bmp = store.createFlashBitmap(bmd);
			bmp.x = x;
			bmp.y = y;
			bmp.width = w;
			bmp.height = h;
			owner.addChild(bmp);
			trackedGlyphs.push({owner: owner, tag: tag, path: path, bitmap: bmp});
		});
	}

	function clearFlashGlyph(owner:DisplayObjectContainer, tag:String, store:GlyphAssetStore):Void {
		bumpSlotToken(owner, tag);
		detachTrackedGlyph(owner, tag, store);
	}

	function detachTrackedGlyph(owner:DisplayObjectContainer, tag:String, store:GlyphAssetStore):Void {
		var i = trackedGlyphs.length - 1;
		while (i >= 0) {
			var entry = trackedGlyphs[i];
			if (entry.owner == owner && entry.tag == tag) {
				store.detachFlashBitmap(entry.bitmap);
				trackedGlyphs.splice(i, 1);
			}
			i--;
		}
	}
}
