# Ditado

[English](README.md)

Ditado por voz no Mac: dê dois toques no ⌘ direito, fale, e o texto é colado no app que você está usando. Tudo roda no seu Mac: a sua voz não sai dele.

**[Baixar o Ditado](https://github.com/TynaTech/Ditado/releases/latest/download/Ditado.dmg)** (grátis, para macOS 15.7 ou mais novo com Apple Silicon)

Para conferir o seu Mac, abra o menu Apple › Sobre Este Mac. O chip precisa ser da Apple (M1 ou mais novo). O app fala português e inglês.

## Instalar

1. [Baixe o Ditado.dmg](https://github.com/TynaTech/Ditado/releases/latest/download/Ditado.dmg) e abra. Ele costuma ficar na pasta Transferências.
2. Uma janela mostra o Ditado e a pasta Aplicativos. Arraste o Ditado para Aplicativos.
3. Abra a pasta Aplicativos e abra o Ditado. O macOS avisa que o app foi baixado da internet: clique em **Abrir**.
4. O Ditado não tem ícone no Dock. Ele fica na barra de menus, no alto da tela, como um microfone. Na primeira vez, abre também a janela **Preparar o Ditado**.
5. **Modelo de voz.** Ele é baixado sozinho, uma única vez. São 574 MB, e o Mac precisa de uns 900 MB livres. Dá para acompanhar o progresso. Se a conexão cair ou você sair do app, o download continua de onde parou. Espere o sinal verde.
6. **Microfone.** Clique em **Liberar** e depois em **Permitir** no aviso do macOS.
7. **Monitoramento de Entrada.** Clique em **Liberar**. Em Ajustes do Sistema › Privacidade e Segurança › Monitoramento de Entrada, ligue o Ditado. Se o macOS oferecer encerrar e reabrir o Ditado, aceite.
8. **Acessibilidade.** Clique em **Liberar**. Em Ajustes do Sistema › Privacidade e Segurança › Acessibilidade, ligue o Ditado.
9. A janela diz **Pronto. Dê dois toques no ⌘ direito e fale.** Feche a janela e experimente.

Bom saber:

- Se você fechar a janela antes do fim, escolha **Preparar o Ditado…** no ícone da barra de menus. Enquanto falta uma permissão, o ícone mostra um pequeno ✕.
- O Ditado se configura para abrir junto com o Mac. Para mudar isso, use **Opções › Abrir com o Mac** no menu dele.
- As versões novas chegam sozinhas. O Ditado procura uma vez por dia, baixa e instala depois de 5 minutos sem uso.

## Usar

Clique onde o texto deve entrar e então:

| Para | Faça isto |
|---|---|
| **Começar** | Dê dois toques rápidos no ⌘ direito. Em teclado Apple, fn duas vezes também funciona. Ou escolha **Iniciar ditado** no menu. |
| **Terminar** | Dê um toque na mesma tecla, ou clique em ✓. |
| **Cancelar** | Clique em ✕, ou aperte Esc. Nada é colado. |

Enquanto você fala, aparece uma pequena barra preta na parte de baixo da tela, com as palavras acima dela. As palavras em cinza ainda podem mudar.

Se você ficar 10 segundos sem falar, o ditado termina sozinho e o texto é colado. Se você não disse nada, ele só se fecha.

O texto também fica na área de transferência, para você colar de novo com ⌘V. Ele substitui o que você tinha copiado antes.

Para o fn funcionar, escolha **Não Fazer Nada** em Ajustes do Sistema › Teclado › Tecla 🌐.

### O menu

- **Histórico:** os seus 10 últimos textos. Clique em um para copiar.
- **Microfone:** escolha qual grava, ou **Padrão do macOS**.
- **Editar dicionário…:** ensine nomes e palavras ao Ditado (veja abaixo).
- **Recuperar último áudio:** aparece quando um ditado não virou texto, por exemplo depois de uma falha. Lê de novo o áudio guardado e copia o texto.
- **Procurar atualizações…:** procura uma versão nova agora.

Em **Opções**:

| Opção | O que faz | No começo |
|---|---|---|
| **Texto ao vivo** | Mostra as palavras enquanto você fala. | Ligada |
| **Beep ao começar** | Toca um beep quando a gravação começa. | Ligada |
| **Silenciar o Mac enquanto grava** | Silencia o som do Mac, menos durante uma chamada. | Ligada |
| **Enter após colar** | Aperta Return depois do texto, o que envia a mensagem em muitos apps. Não vale quando o ditado terminou por silêncio. | Desligada |
| **Abrir com o Mac** | Abre o Ditado quando você liga o Mac. | Ligada |
| **Idioma da fala** | **Português**, **Inglês** ou **Detectar**. | O idioma do Mac, se ele tiver um só e for um destes; senão, Detectar |
| **Idioma do app** | O idioma dos menus e das janelas. | **Automático (o do macOS)** |

### O dicionário

Escolha **Editar dicionário…** e escreva um nome ou termo por linha, os mais importantes primeiro. Salve o arquivo. O próximo ditado já usa.

Para trocar o que ainda sai errado, escreva uma linha no formato `errado = certo`:

```
Kubernetes
Grafana
cloud code = Claude Code
```

A troca vale só para palavras inteiras. Maiúsculas e acentos não importam. Há um limite de termos; o menu avisa se algum está sendo ignorado.

## Permissões

| Permissão | Para que serve |
|---|---|
| **Microfone** | Para gravar a sua voz. |
| **Monitoramento de Entrada** | Para perceber o ⌘ direito (ou o fn) enquanto você está em outro app. |
| **Acessibilidade** | Para colar o texto no app aberto, apertar Return se você escolheu isso, achar a tela em que você está trabalhando e capturar o Esc para cancelar. |

## Privacidade

A voz vira texto no seu Mac, pelo modelo Whisper que roda nele. O Ditado não envia a sua voz nem o seu texto para lugar nenhum. Não tem conta e não coleta estatísticas de uso.

O que fica no seu Mac, em `~/Library/Application Support/Ditado/`:

- **Histórico:** os textos dos últimos 7 dias. Os mais antigos são apagados na próxima vez que você abrir o Ditado ou ditar.
- **Gravações:** o áudio é salvo enquanto você fala, para nada se perder se algo falhar. Ele é apagado assim que o texto entra no histórico, ou quando você cancela. Se um ditado não virou texto, o áudio fica guardado por 7 dias e é apagado na próxima vez que o Ditado abrir depois disso.
- **Dicionário** e **modelo de voz**.

Para ver essa pasta, abra o Finder, escolha **Ir › Ir para a Pasta…** e cole o caminho acima.

O Ditado também escreve anotações técnicas no registro do macOS, como o tempo que uma leitura levou e qual app estava na frente. O que você disse não está nelas.

O texto ditado fica na área de transferência. Como tudo o que você copia, o macOS e outros apps podem lê-lo ali.

O Ditado usa a rede só para duas coisas:

1. Baixar o modelo de voz, uma vez, do Hugging Face.
2. Procurar uma versão nova uma vez por dia, ou quando você pede, e baixá-la do GitHub.

## Compilar a partir do código

É preciso um Mac com Apple Silicon, macOS 15.7 ou mais novo, o Xcode (testado com o Xcode 27) e o [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Não é preciso ter conta de desenvolvedor da Apple.

```sh
git clone https://github.com/TynaTech/Ditado.git
cd Ditado
./scripts/fetch-deps.sh
xcodebuild -project Ditado.xcodeproj -scheme Ditado -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath .build -packageAuthorizationProvider netrc CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO build
```

O app fica em `.build/Build/Products/Release/Ditado.app`.

- O `fetch-deps.sh` baixa o whisper.cpp e o detector de voz, confere os arquivos e cria o `Ditado.xcodeproj` a partir do `project.yml`. Rode de novo ao criar ou apagar arquivos.
- Uma cópia compilada assim é assinada só para o seu Mac e não se atualiza sozinha.
- O macOS pode pedir as permissões de novo a cada compilação. Se o Ditado já aparece ligado na lista mas continua dizendo que falta a permissão, remova-o da lista e adicione de novo.

Para rodar os testes:

```sh
xcodebuild -project Ditado.xcodeproj -scheme Ditado -destination 'platform=macOS,arch=arm64' -derivedDataPath .build -packageAuthorizationProvider netrc CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO test
```

Os testes usam as vozes do macOS Luciana (português) e Samantha (inglês). Os testes que transcrevem só rodam quando o modelo está em `~/.cache/whisper-cpp/ggml-large-v3-turbo-q5_0.bin`.

## Contribuir

Pull requests são bem-vindos: leia o [CONTRIBUTING.md](CONTRIBUTING.md) (em inglês). Não há canal de suporte, e as Issues estão desligadas.

## Licença, nome e ícone

O Ditado é software livre sob a [GNU General Public License, versão 3](LICENSE). © 2026 Tyna Tech LLC.

O nome "Ditado" e o ícone não entram na licença. Quem distribuir uma versão modificada deve usar outro nome e outro ícone.

O Ditado usa o whisper.cpp, o modelo Whisper, o Silero VAD e o Sparkle. As licenças deles estão em **Sobre o Ditado**.
