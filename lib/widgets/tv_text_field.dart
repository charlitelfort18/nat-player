import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/device_layout.dart';
import '../app/theme.dart';

/// A [TextFormField] wrapper that behaves naturally on both touch devices
/// (iPhone / iPad) and Fire TV / Android TV remotes:
///
/// - On touch devices, tapping focuses and opens the keyboard immediately.
/// - On Fire TV, moving the D-pad over the field highlights it WITHOUT popping
///   up the on-screen keyboard. Pressing the remote's center Select/OK button
///   enters edit mode and opens the keyboard; pressing Done or Back exits edit
///   mode and returns focus to the field wrapper.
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

class _TvTextFormFieldState extends State<TvTextFormField> {
  final FocusNode _outerFocus = FocusNode(debugLabel: 'TvTextFieldOuter');
  final FocusNode _textFocus = FocusNode(
    debugLabel: 'TvTextFieldInner',
    canRequestFocus: false,
  );

  bool _outerFocused = false;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _textFocus.addListener(_onTextFocusChanged);
  }

  @override
  void dispose() {
    _textFocus.removeListener(_onTextFocusChanged);
    _outerFocus.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _onTextFocusChanged() {
    if (!_textFocus.hasFocus && _editing && mounted) {
      setState(() {
        _editing = false;
        _textFocus.canRequestFocus = false;
      });
    }
  }

  void _startEditing() {
    setState(() {
      _editing = true;
      _textFocus.canRequestFocus = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
  }

  void _stopEditing({bool refocusOuter = true}) {
    _textFocus.unfocus();
    setState(() {
      _editing = false;
      _textFocus.canRequestFocus = false;
    });
    if (refocusOuter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _outerFocus.requestFocus();
      });
    }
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

        if (_editing) {
          if (key == LogicalKeyboardKey.escape ||
              key == LogicalKeyboardKey.goBack) {
            _stopEditing();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }

        // Not editing: Center/Select/Enter opens the keyboard.
        if (key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.gameButtonA) {
          _startEditing();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () {
          if (!_editing) _startEditing();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: _editing
                  ? NatColors.netflixRed
                  : (_outerFocused ? Colors.white : Colors.transparent),
              width: (_outerFocused || _editing) ? 2.5 : 0,
            ),
            boxShadow: _outerFocused && !_editing
                ? [
                    BoxShadow(
                      color: Colors.white.withValues(alpha: 0.22),
                      blurRadius: 12,
                    ),
                  ]
                : const [],
          ),
          child: TextFormField(
            controller: widget.controller,
            focusNode: _textFocus,
            readOnly: !_editing,
            showCursor: _editing,
            enableInteractiveSelection: _editing,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            obscureText: widget.obscureText,
            decoration: widget.decoration.copyWith(
              suffixText: (_outerFocused && !_editing) ? 'OK to type' : null,
              suffixStyle: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            validator: widget.validator,
            onChanged: widget.onChanged,
            onTap: () {
              if (!_editing) _startEditing();
            },
            onFieldSubmitted: (value) {
              _stopEditing();
              widget.onFieldSubmitted?.call(value);
            },
          ),
        ),
      ),
    );
  }
}
