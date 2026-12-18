/// Applies the controlled device's local policy to a server-authored invite.
///
/// `same_account` is calculated by the signaling server from device ownership;
/// clients must not infer account equality from presence data.
bool shouldAutoAcceptInvite({
  required Map<String, dynamic> payload,
  required bool autoAcceptSameAccount,
}) {
  if (payload['trusted'] == true) return true;
  return autoAcceptSameAccount && payload['same_account'] == true;
}
