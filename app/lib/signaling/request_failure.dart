const _terminalRequestErrorCodes = {
  'invalid_link_key',
  'device_offline',
  'forbidden',
  'invalid_request',
  'invalid_state',
};

bool isTerminalRequestError(Map<String, dynamic> payload) {
  return _terminalRequestErrorCodes.contains(payload['code']?.toString());
}

String requestErrorMessage(Map<String, dynamic> payload) {
  return switch (payload['code']?.toString()) {
    'invalid_link_key' => '链接密钥无效，或目标设备尚未信任本机。请改用链接密钥完成首次信任。',
    'device_offline' => '目标设备已离线，请刷新设备列表后重试。',
    'forbidden' => '没有权限连接该设备。',
    'invalid_request' => '连接请求无效，请检查设备 ID。',
    'invalid_state' => '连接状态已失效，请重新发起连接。',
    _ => payload['message']?.toString() ?? '服务器返回错误',
  };
}
