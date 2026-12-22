import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Ferme proprement le clavier sur Android et iOS (y compris si le TextField
/// précédent a déjà été démonté et que `primaryFocus` est nul).
void dismissAppKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
  try {
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  } catch (_) {}
}

/// Évite un appel IPC plateforme inutile quand aucun champ n'a le focus
/// et que le clavier est déjà fermé.
void dismissAppKeyboardIfVisible() {
  final hasFocus = FocusManager.instance.primaryFocus != null;
  final hasKeyboardInset = WidgetsBinding.instance.platformDispatcher.views.any(
    (view) => view.viewInsets.bottom > 0,
  );
  if (hasFocus || hasKeyboardInset) {
    dismissAppKeyboard();
  }
}

/// Observateur global de navigation fermant le clavier à chaque changement de route.
class KeyboardDismissNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    dismissAppKeyboard();
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    dismissAppKeyboard();
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    dismissAppKeyboard();
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    dismissAppKeyboard();
    super.didRemove(route, previousRoute);
  }

  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) {
    dismissAppKeyboard();
    super.didStartUserGesture(route, previousRoute);
  }
}
