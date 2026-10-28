# Tio Batata TV (Android TV)

Aplicativo Android em modo imersivo para TVs e TV boxes Android. Abre a página HTTPS de pareamento; a TV mostra QR temporário, o responsável o lê pelo ADM autenticado e confirma a loja. Depois do vínculo, a página da TV consulta o terminal e carrega a programação/playlist da loja.

## Build automático

O workflow `.github/workflows/build-apk.yml` compila um APK de depuração em cada alteração deste diretório e publica o arquivo como artifact do GitHub Actions por 14 dias. Para gerar pelo Android Studio, abra `android-tv-app/` como projeto Gradle, JDK 17, Android SDK 35 e execute `assembleDebug`.

## Instalação para teste

O artefato é `app-debug.apk`. Instale em uma TV/TV box Android compatível; o app precisa de internet. A navegação é fixada no domínio seguro do site, JavaScript e armazenamento web ficam habilitados para Supabase, erros TLS são recusados, e a tela permanece ligada e em modo imersivo.

## Estado e limites da primeira versão

- O APK abre a página web de pareamento e reprodução; não contém vídeo/configuração de conteúdo offline.
- O domínio Netlify configurado está pausado por limite de créditos da equipe. O app compila, mas a página não abrirá até a hospedagem voltar.
- Ainda não há assinatura criptográfica do APK nem publicação na Play Store; o build debug serve para teste interno.
