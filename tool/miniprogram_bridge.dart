/// 小程序桥入口：只负责把桥协议挂到 JS 全局。
library;

import 'dart:js_interop';

import 'package:larg_editor/engine/bridge_protocol.dart';

@JS('__LARG_HANDLER__')
external set handler(JSFunction value);

void main() {
  handler = dispatch.toJS;
}
