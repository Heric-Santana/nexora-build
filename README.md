# Nexora 0.1.0

Primeiro MVP do aplicativo privado de conversas Nexora, com identidade preta e
verde. O projeto foi preparado para Android usando Flutter e Supabase.

## O que já funciona

- Entrada por telefone com código SMS.
- Cadastro e entrada por e-mail e senha.
- Contas novas aguardam aprovação do administrador.
- Lista privada de contatos aprovados.
- Criação segura de conversas individuais.
- Mensagens de texto em tempo real.
- Indicador de mensagens não lidas.
- Perfil com nome e nome de usuário.
- Sessão persistente e saída da conta.
- Tema oficial preto e verde do Nexora.

## Antes de executar

Instale no Windows:

1. Flutter estável.
2. Android Studio com Android SDK.
3. Git para Windows.

Depois, extraia o projeto e execute `PREPARAR_NO_WINDOWS.bat`. O script cria os
arquivos Android, baixa as dependências, analisa o código e executa os testes.

> A dependência `supabase_flutter` está fixada em `2.17.2`. O arquivo
> `pubspec.lock` será criado pelo `flutter pub get` no computador de
> desenvolvimento e deve ser mantido no projeto.

## Configurar o backend

1. Crie um projeto em <https://supabase.com/dashboard>.
2. Abra **SQL Editor**, copie todo o conteúdo de `supabase/schema.sql` e execute.
3. Em **Authentication > Providers**, mantenha e-mail ativo.
4. Para login por telefone, habilite telefone e configure um provedor de SMS.
5. No botão **Connect** do projeto, copie a URL e a chave **Publishable** que
   começa com `sb_publishable_`.

Não coloque uma chave `sb_secret_` ou `service_role` dentro do aplicativo.

Veja instruções detalhadas em `docs/CONFIGURACAO_SUPABASE.md`.

## Rodar no celular

Com a depuração USB ativada e o celular conectado:

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://SEU-PROJETO.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_SUA_CHAVE
```

Para gerar o APK, execute `GERAR_APK_WINDOWS.bat`. O resultado ficará em:

```text
build\app\outputs\flutter-apk\app-release.apk
```

## Aprovar usuários no modo privado

Cada pessoa deve abrir o app e solicitar uma conta. Depois, no SQL Editor,
liste as contas pendentes:

```sql
select id, full_name, username, created_at
from public.profiles
where status = 'pending'
order by created_at;
```

Confirme a identidade da pessoa e aprove pelo `id` correto:

```sql
update public.profiles
set status = 'active'
where id = 'UUID-EXATO-DA-PESSOA'
  and status = 'pending';
```

A pessoa toca em **Verificar novamente** e recebe acesso.

## Segurança atual

- Todas as tabelas públicas têm Row Level Security.
- Só integrantes conseguem ler mensagens de uma conversa.
- Só o próprio remetente consegue alterar sua mensagem.
- Usuários não podem aprovar a própria conta nem mudar cargos.
- A criação de conversa individual é atômica e evita duplicidade.
- E-mail e telefone ficam no sistema de autenticação, não no diretório público.
- O app usa somente a chave pública; a segurança real está nas políticas do banco.

Esta versão ainda **não possui criptografia de ponta a ponta**. O tráfego usa
HTTPS/TLS e os dados são protegidos por autenticação e RLS, mas administradores
do backend ainda podem acessar mensagens. Não anuncie esta versão como tendo a
mesma privacidade criptográfica do WhatsApp ou Signal.

## Próximas versões

1. Notificações push.
2. Fotos, documentos e áudios.
3. Grupos e funções de administrador.
4. Mensagens respondidas, editadas e apagadas.
5. Status online e “digitando”.
6. Chamadas de voz e vídeo.
7. Criptografia de ponta a ponta com gerenciamento seguro de chaves.

## Estrutura

```text
lib/
  core/       tema, configuração e utilitários
  models/     perfil, conversa e mensagem
  screens/    login, início, contatos e chat
  services/   autenticação e comunicação com o backend
  widgets/    componentes reutilizáveis
supabase/
  schema.sql  banco, funções, permissões e políticas RLS
test/         testes automatizados
```

