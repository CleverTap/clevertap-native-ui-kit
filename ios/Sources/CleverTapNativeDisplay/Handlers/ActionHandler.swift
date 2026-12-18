//
//  ActionHandler.swift
//  CleverTapNativeDisplay
//
//  Created by Lalitkumar Patil on 05/01/26.
//


// MARK: - Action Handler
// Core action execution engine

import Foundation
import SafariServices
import UIKit

/// Handles execution of actions triggered by Native Display components.
class ActionHandler {

    /// Mutable so the surrounding view/cell can rebind listeners without
    /// rebuilding the handler. Stable handler identity is required for the
    /// per-impression contract of `fireSystemEvent` — recreating it on every
    /// listener change would defeat that.
    weak var actionListener: NativeDisplayActionListener?
    weak var componentListener: NativeDisplayComponentListener?
    private let unitId: String?

    init(
        actionListener: NativeDisplayActionListener? = nil,
        componentListener: NativeDisplayComponentListener? = nil,
        unitId: String? = nil
    ) {
        self.actionListener = actionListener
        self.componentListener = componentListener
        self.unitId = unitId
    }
    
    // MARK: - Public Methods
    
    /// Execute an action based on its type.
    /// - Parameters:
    ///   - action: The action to execute
    ///   - nodeId: The ID of the node that triggered this action
    ///   - interactionType: The type of interaction that triggered this action
    func handleAction(
        _ action: Action,
        nodeId: String,
        interactionType: InteractionType = .click
    ) {
        Task { @MainActor in
            do {
                NDLogger.d(Self.self, "Handling action for node: \(nodeId)")

                // Notify component listener first (if interested in this node)
                let shouldProceed = notifyComponentListener(
                    nodeId: nodeId,
                    interactionType: interactionType,
                    hasServerAction: true
                )

                // If component listener consumed the interaction, stop here
                guard shouldProceed else {
                    NDLogger.d(Self.self, "Component listener consumed interaction for node: \(nodeId)")
                    return
                }
                
                // Proceed with server action
                switch action {
                case .openUrl(let openUrlAction):
                    try await handleOpenUrl(openUrlAction, nodeId: nodeId)
                case .custom(let customAction):
                    handleCustomAction(customAction, nodeId: nodeId)
                case .navigate(let navigateAction):
                    handleNavigate(navigateAction, nodeId: nodeId)
                case .trackEvent(let trackEventAction):
                    handleTrackEvent(trackEventAction, nodeId: nodeId)
                case .composite(let compositeAction):
                    try await handleCompositeAction(compositeAction, nodeId: nodeId)
                }
            } catch {
                NDLogger.e(Self.self, "Error handling action for node: \(nodeId), error: \(error)")
                actionListener?.onActionError(action: action, error: error)
            }
        }
    }

    /// Execute a lifecycle action (onAppear/onDisappear).
    /// These bypass the component listener since they are not user interactions.
    /// - Parameters:
    ///   - action: The action to execute
    ///   - nodeId: The ID of the node that triggered this action
    func handleLifecycleAction(
        _ action: Action,
        nodeId: String
    ) {
        Task { @MainActor in
            do {
                NDLogger.d(Self.self, "Handling lifecycle action for node: \(nodeId)")
                switch action {
                case .openUrl(let openUrlAction):
                    try await handleOpenUrl(openUrlAction, nodeId: nodeId)
                case .custom(let customAction):
                    handleCustomAction(customAction, nodeId: nodeId)
                case .navigate(let navigateAction):
                    handleNavigate(navigateAction, nodeId: nodeId)
                case .trackEvent(let trackEventAction):
                    handleTrackEvent(trackEventAction, nodeId: nodeId)
                case .composite(let compositeAction):
                    try await handleCompositeAction(compositeAction, nodeId: nodeId)
                }
            } catch {
                NDLogger.e(Self.self, "Error handling lifecycle action for node: \(nodeId) - \(error)")
                actionListener?.onActionError(action: action, error: error)
            }
        }
    }

    /// Fire a hardcoded system event through the action listener and, when a
    /// CleverTap Core SDK instance is wired into `NativeDisplayBridge.shared`,
    /// auto-forward `Notification Viewed` / `Notification Clicked` to Core SDK's
    /// attribution APIs (`-[CleverTap recordDisplayUnitViewedEventForID:]` /
    /// `-[CleverTap recordDisplayUnitClickedEventForID:]`).
    ///
    /// System events are SDK-level events that always fire (not server-driven).
    /// Bridge push methods short-circuit when no Core SDK instance is attached,
    /// so this stays a graceful no-op in standalone use.
    ///
    /// Per-impression cadence is the caller's responsibility — the renderer
    /// gates `Notification Viewed` on the root view's `.onAppear` so each
    /// appearance produces one event. This method itself does NOT dedupe.
    ///
    /// - Parameters:
    ///   - eventName: The system event name (e.g., "Notification Viewed")
    ///   - properties: Optional event properties
    func fireSystemEvent(eventName: String, properties: [String: Any]? = nil) {
        Task { @MainActor in
            NDLogger.d(Self.self, "Firing system event: \(eventName)")
            actionListener?.onTrackEvent(eventName: eventName, properties: properties)
            if let unitId = unitId {
                switch eventName {
                case "Notification Viewed":
                    actionListener?.onDisplayUnitViewed?(unitId: unitId)
                    NativeDisplayBridge.shared.pushViewedEvent(unitId: unitId)
                case "Notification Clicked":
                    actionListener?.onDisplayUnitClicked?(unitId: unitId)
                    NativeDisplayBridge.shared.pushClickedEvent(unitId: unitId, extras: properties)
                default:
                    break
                }
            }
        }
    }

    /// Fire a per-slide gallery impression (FR8) — an extra, slide-level
    /// `Notification Viewed` that carries the slide's attribution
    /// (`wzrk_element_id` + `wzrk_index`). This is additive: the unit-level
    /// `Notification Viewed` still fires once via `fireSystemEvent`.
    ///
    /// Deduped per `(unitId, index)` per unit impression via `ViewedSlidesTracker`,
    /// so a slide becoming the settled current slide multiple times (e.g. swiping
    /// back to it) fires only once; `clearViewedSlides()` on gallery teardown lets
    /// a re-entry re-fire. No-op when there is no `unitId` (standalone render).
    ///
    /// Attribution for the per-slide view is built the SAME way element clicks are:
    /// the settled slide's `onClick` action is spread so its BE-injected `wzrk_*`
    /// metadata rides the event, falling back to `wzrk_element_id` (slide id) +
    /// `wzrk_index` when the slide carried no action (see
    /// `ActionAttributionExtras.slideViewed`).
    ///
    /// - Parameters:
    ///   - action: The settled slide's `onClick` action (carries BE-injected
    ///     attribution), or `nil` for a plain slide.
    ///   - elementId: The gallery child (slide) id.
    ///   - index: The 0-based slide index.
    func fireSlideViewed(action: Action?, elementId: String, index: Int) {
        guard let unitId = unitId else { return }
        guard ViewedSlidesTracker.markViewedIfNew(unitId: unitId, index: index) else { return }
        Task { @MainActor in
            NDLogger.d(Self.self, "Firing per-slide impression: unit=\(unitId) index=\(index) element=\(elementId)")
            componentListener?.onDisplaySlideViewed?(unitId: unitId, index: index, elementId: elementId)
            let extras = ActionAttributionExtras.slideViewed(action: action, elementId: elementId, index: index)
            NativeDisplayBridge.shared.pushSlideViewedEvent(unitId: unitId, extras: extras)
        }
    }

    /// Clear this unit's per-slide impression dedupe state (its gallery left the
    /// hierarchy) so a subsequent re-entry re-fires every slide impression.
    /// No-op when there is no `unitId`.
    func clearViewedSlides() {
        guard let unitId = unitId else { return }
        ViewedSlidesTracker.remove(unitId: unitId)
    }

    /// Handle interaction for components without server actions.
    /// - Parameters:
    ///   - nodeId: The ID of the component
    ///   - interactionType: The type of interaction
    func handleInteractionWithoutAction(
        nodeId: String,
        interactionType: InteractionType
    ) {
        Task { @MainActor in
            NDLogger.d(Self.self, "Handling interaction without action for node: \(nodeId)")
            _ = notifyComponentListener(
                nodeId: nodeId,
                interactionType: interactionType,
                hasServerAction: false
            )
        }
    }
    
    // MARK: - Private Helper Methods
    
    /// Notify component listener about an interaction.
    /// - Returns: true if should proceed with server action, false if consumed by listener
    @MainActor
    private func notifyComponentListener(
        nodeId: String,
        interactionType: InteractionType,
        hasServerAction: Bool
    ) -> Bool {
        guard let listener = componentListener else {
            return true // No listener, proceed with server action
        }
        
        // Check if listener is interested in this node
        let interestedNodeIds = listener.getInterestedNodeIds()
        let isInterested = interestedNodeIds == nil || interestedNodeIds?.contains(nodeId) == true
        
        guard isInterested else {
            return true // Not interested, proceed with server action
        }
        
        // Call listener and check if it consumed the interaction
        let consumed = listener.onComponentInteraction(
            nodeId: nodeId,
            interactionType: interactionType,
            hasServerAction: hasServerAction
        )
        
        if consumed {
            NDLogger.d(Self.self, "Component listener consumed interaction for: \(nodeId)")
        }
        
        return !consumed // Return true if NOT consumed (should proceed)
    }
    
    // MARK: - Action Handlers
    
    @MainActor
    private func handleOpenUrl(_ action: Action.OpenUrlAction, nodeId: String) async throws {
        NDLogger.d(Self.self, "Opening URL: \(action.url)")
        
        // Ask listener if they want to handle it
        let handled = actionListener?.onOpenUrl(
            url: action.url,
            openInBrowser: action.openInBrowser
        ) ?? false
        
        // If listener didn't handle it, use default behavior
        guard !handled else {
            return
        }
        
        // Execute default URL opening
        try executeDefaultOpenUrl(action)
    }
    
    @MainActor
    private func executeDefaultOpenUrl(_ action: Action.OpenUrlAction) throws {
        guard let url = URL(string: action.url) else {
            throw ActionError.invalidUrl(action.url)
        }

        if action.customTabsEnabled {
            openInSafariViewController(url)
        } else {
            // Matches Core SDK CleverTap.m openURL:forModule: behavior exactly.
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }
    
    @MainActor
    private func openInSafariViewController(_ url: URL) {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first?.rootViewController else {
            // Fallback to external browser if we can't get root view controller
            UIApplication.shared.open(url)
            return
        }
        
        let safariVC = SFSafariViewController(url: url)
        safariVC.modalPresentationStyle = .pageSheet
        rootViewController.present(safariVC, animated: true)
    }
    
    @MainActor
    private func handleCustomAction(_ action: Action.CustomAction, nodeId: String) {
        NDLogger.d(Self.self, "Executing custom action: \(action.key)")
        
        let parsedValue = parseAnyCodableValue(action.value)
        
        actionListener?.onCustomAction(
            key: action.key,
            value: parsedValue,
            metadata: action.metadata
        )
    }
    
    @MainActor
    private func handleNavigate(_ action: Action.NavigateAction, nodeId: String) {
        NDLogger.d(Self.self, "Navigating to: \(action.destination)")
        
        actionListener?.onNavigate(
            destination: action.destination,
            params: action.params
        )
    }
    
    @MainActor
    private func handleTrackEvent(_ action: Action.TrackEventAction, nodeId: String) {
        NDLogger.d(Self.self, "Tracking event: \(action.eventName)")
        
        let parsedProperties = action.properties?.compactMapValues { parseAnyCodableValue($0) }
        
        actionListener?.onTrackEvent(
            eventName: action.eventName,
            properties: parsedProperties
        )
    }
    
    @MainActor
    private func handleCompositeAction(_ action: Action.CompositeAction, nodeId: String) async throws {
        NDLogger.d(Self.self, "Executing composite action with \(action.actions.count) sub-actions (\(action.executionMode))")
        
        switch action.executionMode {
        case .sequential:
            // Execute one after another
            for subAction in action.actions {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    handleAction(subAction, nodeId: "\(nodeId)-composite", interactionType: .click)
                    continuation.resume()
                }
            }
            
        case .parallel:
            // Execute all at once
            await withTaskGroup(of: Void.self) { group in
                for subAction in action.actions {
                    group.addTask {
                        self.handleAction(subAction, nodeId: "\(nodeId)-composite", interactionType: .click)
                    }
                }
            }
        }
    }
    
    // MARK: - Value Parsing
    
    /// Convert AnyCodable to usable Swift types.
    private func parseAnyCodableValue(_ anyCodable: AnyCodable) -> Any? {
        let value = anyCodable.value
        
        if value is NSNull {
            return nil
        } else if let bool = value as? Bool {
            return bool
        } else if let int = value as? Int {
            return int
        } else if let double = value as? Double {
            return double
        } else if let string = value as? String {
            return string
        } else if let array = value as? [Any] {
            return array.map { item in
                if let anyCodableItem = item as? AnyCodable {
                    return parseAnyCodableValue(anyCodableItem)
                }
                return item
            }
        } else if let dict = value as? [String: Any] {
            return dict.mapValues { item in
                if let anyCodableItem = item as? AnyCodable {
                    return parseAnyCodableValue(anyCodableItem)
                }
                return item
            }
        }
        
        return value
    }
}

// MARK: - Action Errors

enum ActionError: LocalizedError {
    case invalidUrl(String)
    case invalidUrlScheme(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidUrl(let url):
            return "Invalid URL: \(url)"
        case .invalidUrlScheme(let scheme):
            return "Invalid URL scheme: \(scheme)"
        }
    }
}
