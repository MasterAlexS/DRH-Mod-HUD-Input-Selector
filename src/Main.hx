package mods.hud_input_selector;

import brain.assetRepository.AssetLoadingComponent;
import brain.logger.Logger;
import facade.DBFacade;
import mods.api.Context;
import mods.api.Mod;
import mods.api.Subscription;
import mods.api.dungeon.Floor;
import mods.api.dungeon.Hero;
import openfl.Lib;
import openfl.display.Bitmap;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.display.MovieClip;
import openfl.events.Event;
import steamInput.SteamInputManager;

/**
 * HUD Input Selector (v1.3.0)
 *
 * Orchestrates live device detection, DRH KeyBindings resolution, controller glyph
 * style overrides, StarlingHud patching, and Flash/DisplayList overlays
 * (Revive Ally, Spectate, Chat Scrollbar, Town & Inventory Equip Pickers).
 */
@:access(steamInput.SteamInputManager)
class Main extends Mod {
	static final MONITORED_LAYERS:Array<Int> = [30, 50, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 105];
	static final COUNT_CHECK_LAYERS:Array<Int> = [52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 105];
	static inline final FLASH_FOLLOWUP_DELAY_MS = 150;

	var context:Null<Context>;
	var facade:Null<DBFacade>;

	var config:Config;
	var catalog:GlyphCatalog;
	var store:GlyphAssetStore;
	var detector:DeviceDetector;
	var starlingPatcher:StarlingHudPatcher;
	var flashPatcher:FlashHudPatcher;
	var assetLoader:Null<AssetLoadingComponent>;

	var subscriptions:Array<Subscription> = [];
	var layerListeners:Array<{target:DisplayObjectContainer, handler:Event->Void}> = [];
	var keyBindingListener:Null<String->Void>;
	var enterFrameHooked:Bool = false;
	var context3dHooked:Bool = false;

	var dirty:Bool = true;
	var flashUiDirty:Bool = true;
	var flashFollowUpAtMs:Int = 0;
	var isSyncing:Bool = false;

	var cachedBindingSig:String = "";
	var bindingsDirty:Bool = true;
	var cachedStateKey:String = "";
	var cachedStateKeyDevice:String = "";
	var stateKeyDirty:Bool = true;

	var lastStateKey:String = "";
	var lastBindingSig:String = "";
	var lastMenuMode:Bool = false;
	var lastStateName:String = "";
	var lastHudInstance:Dynamic = null;
	var lastUiLayerCountHash:Int = -1;

	override public function init(context:Context):Void {
		this.context = context;
		config = new Config(context, onConfigChanged);
	}

	override public function ready(context:Context):Void {
		this.context = context;
		facade = context.core != null ? context.core.facade : null;
		if (facade == null) {
			Logger.warn("hud_input_selector: DBFacade unavailable in ready()");
			return;
		}

		assetLoader = new AssetLoadingComponent(facade);
		catalog = new GlyphCatalog();
		store = new GlyphAssetStore();
		detector = new DeviceDetector(facade, config, onDeviceChanged, onSteamGlyphsUpdated, onControllerDisconnected);
		starlingPatcher = new StarlingHudPatcher();
		flashPatcher = new FlashHudPatcher();

		config.markReady();

		subscriptions.push(context.onFloorEnter(function(_:Floor) {
			requestFullSync();
		}));
		subscriptions.push(context.onHeroSpawned(function(hero:Hero) {
			if (hero != null && hero.local) {
				requestFullSync();
			}
		}));
		subscriptions.push(context.onTownEnter(function() {
			requestFullSync();
		}));

		if (facade.keyBindings != null) {
			keyBindingListener = onKeyBindingChanged;
			facade.keyBindings.addChangeListener(keyBindingListener);
		}

		hookLayerListeners();

		if (facade.stageRef != null) {
			facade.stageRef.addEventListener(Event.ENTER_FRAME, onFrame);
			enterFrameHooked = true;
			if (facade.stageRef.stage3Ds != null && facade.stageRef.stage3Ds.length > 0) {
				facade.stageRef.stage3Ds[0].addEventListener(Event.CONTEXT3D_CREATE, onContext3DCreated);
				context3dHooked = true;
			}
		}

		requestFullSync();
	}

	override public function dispose():Void {
		if (facade != null && facade.stageRef != null) {
			if (enterFrameHooked) {
				facade.stageRef.removeEventListener(Event.ENTER_FRAME, onFrame);
				enterFrameHooked = false;
			}
			if (context3dHooked && facade.stageRef.stage3Ds != null && facade.stageRef.stage3Ds.length > 0) {
				facade.stageRef.stage3Ds[0].removeEventListener(Event.CONTEXT3D_CREATE, onContext3DCreated);
				context3dHooked = false;
			}
		}

		for (entry in layerListeners) {
			if (entry.target != null) {
				entry.target.removeEventListener(Event.ADDED, entry.handler);
			}
		}
		layerListeners = [];

		if (facade != null && facade.keyBindings != null && keyBindingListener != null) {
			facade.keyBindings.removeChangeListener(keyBindingListener);
			keyBindingListener = null;
		}

		for (sub in subscriptions) {
			if (sub != null) {
				sub.cancel();
			}
		}
		subscriptions = [];

		if (starlingPatcher != null && store != null) {
			starlingPatcher.cleanup(store);
		}
		if (flashPatcher != null && store != null) {
			flashPatcher.cleanup(store);
		}
		if (catalog != null) {
			catalog.clearLiveSteamPaths();
		}
		if (detector != null) {
			detector.dispose();
		}
		if (store != null) {
			store.dispose();
		}
		if (config != null) {
			config.dispose();
		}
		if (assetLoader != null) {
			assetLoader.destroy();
			assetLoader = null;
		}

		facade = null;
		context = null;
	}

	function hookLayerListeners():Void {
		if (facade == null || facade.sceneGraphManager == null) {
			return;
		}
		for (layerId in MONITORED_LAYERS) {
			var layer = facade.sceneGraphManager.getLayer(layerId);
			if (layer != null) {
				var isLayer30 = (layerId == 30);
				var handler = function(e:Event) {
					var targetDisp:DisplayObject = Std.isOfType(e.target, DisplayObject) ? cast e.target : null;
					if (targetDisp == null) {
						return;
					}
					if (targetDisp.parent != layer) {
						if (
							!isLayer30
							&& Std.isOfType(targetDisp, Bitmap)
							&& flashPatcher != null
							&& !flashPatcher.isTrackedBitmap(cast targetDisp)
							&& Math.abs(targetDisp.x - 13) < 2
							&& Math.abs(targetDisp.y + 50) < 2
						) {
							flashUiDirty = true;
						}
						return;
					}
					if (!Std.isOfType(targetDisp, DisplayObjectContainer)) {
						return;
					}
					if (isLayer30) {
						var mc:MovieClip = Std.isOfType(targetDisp, MovieClip) ? cast targetDisp : null;
						if (mc == null || mc.getChildByName("up") == null || mc.getChildByName("over") == null || mc.getChildByName("label") == null) {
							return;
						}
					}
					flashUiDirty = true;
				};
				layer.addEventListener(Event.ADDED, handler);
				layerListeners.push({target: layer, handler: handler});
			}
		}
	}

	function requestFullSync():Void {
		dirty = true;
		flashUiDirty = true;
	}

	function onConfigChanged(glyphPrefChanged:Bool):Void {
		if (detector != null) {
			detector.syncVanillaPromptState();
		}
		if (store != null) {
			store.clearFailedPaths();
		}
		bindingsDirty = true;
		stateKeyDirty = true;
		requestFullSync();
	}

	function onDeviceChanged():Void {
		requestFullSync();
	}

	function onControllerDisconnected():Void {
		if (catalog != null) {
			catalog.clearLiveSteamPaths();
		}
		if (detector != null && detector.getResolvedDevice() == "controller") {
			requestFullSync();
		}
	}

	function onSteamGlyphsUpdated():Void {
		if (catalog == null || facade == null || config == null || detector == null) {
			return;
		}
		var changed = catalog.captureLiveSteamPaths(facade);
		if (changed && detector.getResolvedDevice() == "controller") {
			requestFullSync();
		}
	}

	function onKeyBindingChanged(_:String):Void {
		bindingsDirty = true;
		requestFullSync();
	}

	function onContext3DCreated(_:Event):Void {
		if (store != null) {
			store.invalidateTextures();
		}
		if (starlingPatcher != null) {
			starlingPatcher.invalidateTracking();
		}
		requestFullSync();
	}

	function onFrame(_:Event):Void {
		if (isSyncing || facade == null || detector == null || config == null) {
			return;
		}
		isSyncing = true;
		try {
			detector.updateFrame();
			var resolvedDevice = detector.getResolvedDevice();

			if (stateKeyDirty || resolvedDevice != cachedStateKeyDevice) {
				cachedStateKey = config.buildStateKey(resolvedDevice);
				cachedStateKeyDevice = resolvedDevice;
				stateKeyDirty = false;
			}
			if (bindingsDirty) {
				cachedBindingSig = BindingResolver.getSignature(facade, config.buttonsUsed);
				bindingsDirty = false;
			}
			var stateKey = cachedStateKey;
			var bindingSig = cachedBindingSig;

			var sim:Null<SteamInputManager> = facade.steamInputManager;
			var menuMode = sim != null && sim.isUsingMenuControlsInsteadOfInGameControls;
			var stateName = facade.mainStateMachine != null ? facade.mainStateMachine.currentStateName : "";

			var sHud = StarlingHudPatcher.getLive();
			var starlingNeeds = sHud != null && starlingPatcher.needsEnforce(facade, sHud, stateKey, bindingSig);
			var stateChanged = (stateKey != lastStateKey)
				|| (bindingSig != lastBindingSig)
				|| (menuMode != lastMenuMode)
				|| (stateName != lastStateName)
				|| (facade.hud != lastHudInstance);

			checkSceneLayerChildCounts();

			if (dirty || starlingNeeds || stateChanged) {
				if (resolvedDevice == "controller") {
					catalog.captureLiveSteamPaths(facade);
				}

				if (sHud != null) {
					starlingPatcher.enforce(facade, sHud, config, catalog, store, assetLoader, resolvedDevice, stateKey, bindingSig);
				} else {
					starlingPatcher.invalidateTracking();
				}

				flashPatcher.enforceAll(facade, config, catalog, store, assetLoader, resolvedDevice, sHud == null);

				lastStateKey = stateKey;
				lastBindingSig = bindingSig;
				lastMenuMode = menuMode;
				lastStateName = stateName;
				lastHudInstance = facade.hud;
				dirty = false;
				flashUiDirty = false;
				flashFollowUpAtMs = 0;
			} else {
				if (sHud != null) {
					starlingPatcher.updateConsumableGrayscale(sHud, store, assetLoader);
				}
				var now = Lib.getTimer();
				if (flashUiDirty) {
					flashUiDirty = false;
					flashFollowUpAtMs = now + FLASH_FOLLOWUP_DELAY_MS;
					flashPatcher.enforceOverlaysOnly(facade, config, catalog, store, assetLoader, resolvedDevice);
				} else if (flashFollowUpAtMs > 0 && now >= flashFollowUpAtMs) {
					flashFollowUpAtMs = 0;
					flashPatcher.enforceOverlaysOnly(facade, config, catalog, store, assetLoader, resolvedDevice);
				}
			}
		} catch (err:Dynamic) {
			Logger.warn("hud_input_selector: onFrame error: " + Std.string(err));
		}
		isSyncing = false;
	}

	function checkSceneLayerChildCounts():Void {
		if (facade == null || facade.sceneGraphManager == null) {
			return;
		}
		var hash = 0;
		for (layerId in COUNT_CHECK_LAYERS) {
			var l = facade.sceneGraphManager.getLayer(layerId);
			hash = hash * 31 + (l != null ? l.numChildren : 0);
		}
		if (hash != lastUiLayerCountHash) {
			lastUiLayerCountHash = hash;
			flashUiDirty = true;
		}
	}
}
