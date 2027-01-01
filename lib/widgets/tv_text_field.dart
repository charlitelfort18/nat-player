import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/device_layout.dart';
import '../app/theme.dart';

/// Shared click-to-type input used across Login, Settings, and Search.
///
/// - On touch devices (iPhone / iPad), renders a standard [TextFormField].
/// - On Fire TV / Android TV, while browsing via D-pad (`_editing == false`),
///   NO [EditableText] / native IME input is mounted at all — only a read-only
///   focusable [InputDecorator] row inside a [FormField]. FireOS therefore
///   cannot auto-launch the soft keyboard on focus.
/// - Pressing `DPAD_CENTER` / `Select` / `Enter` activates edit mode, mounts
///   the real [TextFormField], and opens the Fire TV keyboard.
/// - Pressing `Done`, `Back`, or dismissing the keyboard closes the IME,
///   unmounts the [EditableText], and returns focus cleanly to the row.
class TvTextFormField extends StatefulWidget {
  const TvTextFormField({
    super.key,
    required this.controller,
    required this.decoration,
    this.keyboardType,
    this.textInputAction = TextInputAction.done,
    this.obscureText = false,
    this.autofocus = false,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.forceTvMode,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final bool obscureText;
  final bool autofocus;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final void Function(String)? onFieldSubmitted;
  final bool? forceTvMode;

  @override
  State<TvTextFormField> createState() => _TvTextFormFieldState();
}

class _TvTextFormFieldState extends State<TvTextFormField>
    with WidgetsBindingObserver {
  final FocusNode _outerFocus = FocusNode(debugLabel: 'ClickToTypeRow');
  FocusNode? _textFocus;

  bool _outerFocused = false;
  bool _editing = false;
  double _lastBottomInset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant TvTextFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    _outerFocus.dispose();
    _textFocus?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted && !_editing) setState(() {});
  }

  /// Detects when the user dismisses the Fire TV soft keyboard via the remote
  /// Back button while in edit mode, and cleanly returns to read-only row mode.
  @override
  void didChangeMetrics() {
    if (!_editing || !mounted) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) return;
    final bottomInset = view.viewInsets.bottom;
    if (_lastBottomInset > 0 && bottomInset == 0) {
      _stopEditing(refocusOuter: true);
    }
    _lastBottomInset = bottomInset;
  }

  void _startEditing() {
    if (_editing) return;
    _textFocus?.dispose();
    _textFocus = FocusNode(debugLabel: 'ClickToTypeEditor')
      ..addListener(_onEditorFocusChanged);
    _lastBottomInset = 0;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) {
        _textFocus?.requestFocus();
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      }
    });
  }

  void _onEditorFocusChanged() {
    if (_editing && _textFocus != null && !_textFocus!.hasFocus && mounted) {
      _stopEditing(refocusOuter: false);
    }
  }

  void _stopEditing({bool refocusOuter = true}) {
    if (!_editing) return;
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    final oldFocus = _textFocus;
    _textFocus = null;
    oldFocus?.removeListener(_onEditorFocusChanged);
    oldFocus?.unfocus();
    setState(() => _editing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldFocus?.dispose();
      if (refocusOuter && mounted) {
        _outerFocus.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isTv = DeviceLayout.isTv(context, forceTvMode: widget.forceTvMode);

    if (!isTv) {
      return TextFormField(
        controller: widget.controller,
        autofocus: widget.autofocus,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        obscureText: widget.obscureText,
        decoration: widget.decoration,
        validator: widget.validator,
        onChanged: widget.onChanged,
        onFieldSubmitted: widget.onFieldSubmitted,
      );
    }

    // Active edit mode: mount real TextFormField & open Fire TV keyboard.
    if (_editing) {
      return Focus(
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.escape ||
                  event.logicalKey == LogicalKeyboardKey.goBack)) {
            _stopEditing(refocusOuter: true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: NatColors.netflixRed, width: 2.5),
          ),
          child: TextFormField(
            controller: widget.controller,
            focusNode: _textFocus,
            autofocus: true,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            obscureText: widget.obscureText,
            decoration: widget.decoration,
            validator: widget.validator,
            onChanged: widget.onChanged,
            onEditingComplete: () => _stopEditing(refocusOuter: true),
            onFieldSubmitted: (value) {
              _stopEditing(refocusOuter: true);
              widget.onFieldSubmitted?.call(value);
            },
          ),
        ),
      );
    }

    // Read-only TV browsing mode: NO EditableText in widget tree at all,
    // so FireOS can NEVER auto-open the soft keyboard on D-pad focus.
    return FormField<String>(
      initialValue: widget.controller.text,
      validator: (_) => widget.validator?.call(widget.controller.text),
      builder: (fieldState) {
        final rawText = widget.controller.text;
        final isEmpty = rawText.isEmpty;
        final displayText = isEmpty
            ? (widget.decoration.hintText ?? '')
            : (widget.obscureText ? '•' * rawText.length : rawText);

        return Focus(
          focusNode: _outerFocus,
          autofocus: widget.autofocus,
          onFocusChange: (focused) {
            setState(() => _outerFocused = focused);
            if (focused && mounted) {
              Scrollable.ensureVisible(
                context,
                alignment: 0.4,
                duration: const Duration(milliseconds: 160),
              );
            }
          },
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.select ||
                key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.gameButtonA) {
              _startEditing();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: _startEditing,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 130),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: _outerFocused ? Colors.white : Colors.transparent,
                  width: _outerFocused ? 2.5 : 0,
                ),
                boxShadow: _outerFocused
                    ? [
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.22),
                          blurRadius: 12,
                        ),
                      ]
                    : const [],
              ),
              child: InputDecorator(
                isFocused: false,
                isEmpty: isEmpty && (widget.decoration.hintText ?? '').isEmpty,
                decoration: widget.decoration.copyWith(
                  errorText: fieldState.errorText,
                  suffixText: _outerFocused ? 'OK to type' : null,
                  suffixStyle: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  displayText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isEmpty
                        ? NatColors.textSecondary
                        : NatColors.textPrimary,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
