class AppConfig {
  const AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static const privacyUrl =
      'https://nexora-privacidade.hericaraujosantana.chatgpt.site/#privacidade';
  static const accountDeletionUrl =
      'https://nexora-privacidade.hericaraujosantana.chatgpt.site/#exclusao';
  static const supportUrl =
      'https://nexora-privacidade.hericaraujosantana.chatgpt.site/#suporte';

  static bool get isConfigured =>
      Uri.tryParse(supabaseUrl)?.hasScheme == true &&
      supabasePublishableKey.startsWith('sb_publishable_');
}
