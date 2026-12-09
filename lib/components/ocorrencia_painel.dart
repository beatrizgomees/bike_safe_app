import 'dart:typed_data';

import 'package:bikesafe_app/dashboard_controller.dart';
import 'package:bikesafe_app/models/ocorrencia.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Roxo da comunidade: diferente do laranja dos acidentes oficiais e do
/// verde/azul das ciclovias e ciclofaixas.
const corComunidade = Color(0xFF6D28D9);
const _corValidacao = Color(0xFF8B7FB8);

/// Marcador no mapa: cheio quando confirmada, claro e com "?" em validação.
class MarcadorOcorrencia extends StatelessWidget {
  const MarcadorOcorrencia(this.o, {super.key});

  final Ocorrencia o;

  @override
  Widget build(BuildContext context) {
    final cor = o.confirmada ? corComunidade : _corValidacao;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: o.confirmada ? corComunidade : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: o.confirmada ? Colors.white : cor, width: 3),
            boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x33000000))],
          ),
          child: Icon(o.icone, size: 18, color: o.confirmada ? Colors.white : cor),
        ),
        Positioned(
          right: -7,
          top: -7,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cor, width: 1.5),
            ),
            child: Text(o.confirmada ? '${o.indice}' : '?',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cor)),
          ),
        ),
      ],
    );
  }
}

/// Abre o painel da ocorrência (detalhe, votos e evidências).
Future<void> abrirOcorrencia(BuildContext context, DashboardController c, Ocorrencia o) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _PainelOcorrencia(c: c, inicial: o),
  );
}

class _PainelOcorrencia extends StatefulWidget {
  const _PainelOcorrencia({required this.c, required this.inicial});

  final DashboardController c;
  final Ocorrencia inicial;

  @override
  State<_PainelOcorrencia> createState() => _PainelOcorrenciaState();
}

class _PainelOcorrenciaState extends State<_PainelOcorrencia> {
  late Ocorrencia o = widget.inicial;
  bool _ocupado = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _executar(() => widget.c.detalheOcorrencia(o.id)); // traz as evidências
  }

  Future<void> _executar(Future<Ocorrencia?> Function() acao) async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final nova = await acao();
      if (mounted && nova != null) setState(() => o = nova);
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível concluir. Tente de novo.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _adicionarEvidencia() async {
    final enviada = await showDialog<({String? comentario, Uint8List? foto})>(
      context: context,
      builder: (_) => const _DialogoEvidencia(),
    );
    if (enviada == null) return;
    await _executar(() => widget.c.enviarEvidencia(o.id, enviada.comentario, enviada.foto));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final corNivel = switch (o.nivel) {
      'alta' => const Color(0xFF15803D),
      'media' => const Color(0xFFB45309),
      _ => const Color(0xFFB91C1C),
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            // Cabeçalho
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: corComunidade.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(o.icone, color: corComunidade),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.rotulo, style: tt.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  if (o.endereco != null)
                    Text(o.endereco!, style: TextStyle(color: cs.onSurfaceVariant)),
                  if (o.textoReportadoPor != null)
                    Text(o.textoReportadoPor!,
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                ]),
              ),
              Chip(
                label: Text(o.confirmada ? 'Confirmada' : 'Em validação'),
                avatar: Icon(o.confirmada ? Icons.verified : Icons.hourglass_top, size: 16),
                visualDensity: VisualDensity.compact,
              ),
            ]),
            const SizedBox(height: 20),

            // Índice de confiabilidade
            Row(children: [
              Text('Confiabilidade', style: tt.titleSmall),
              const Spacer(),
              Text('${o.indice} · ${o.rotuloNivel}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: corNivel)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: o.indice / 100,
                minHeight: 10,
                color: corNivel,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 16, runSpacing: 4, children: [
              _Contagem(Icons.thumb_up_alt_outlined, '${o.confirmacoes} confirmaram'),
              _Contagem(Icons.thumb_down_alt_outlined, '${o.negacoes} negaram'),
              _Contagem(Icons.photo_camera_outlined, '${o.evidencias} com evidência'),
            ]),
            const SizedBox(height: 20),

            // Votos
            Text(
              o.meuVoto == 'reportou'
                  ? 'Você reportou este problema. Ele ainda está lá?'
                  : 'Este problema ainda está lá?',
              style: tt.titleSmall,
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: _BotaoVoto(
                  texto: 'Confirmar',
                  icone: Icons.check,
                  marcado: o.meuVoto == 'confirma',
                  aoTocar: _ocupado ? null : () => _executar(() => widget.c.votar(o.id, 'confirma')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BotaoVoto(
                  texto: 'Negar',
                  icone: Icons.close,
                  marcado: o.meuVoto == 'nega',
                  aoTocar: _ocupado ? null : () => _executar(() => widget.c.votar(o.id, 'nega')),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _adicionarEvidencia,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Adicionar evidência'),
            ),
            if (_ocupado) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, style: TextStyle(color: cs.error)),
              ),

            // Evidências
            if (o.listaEvidencias.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Evidências', style: tt.titleSmall),
              const SizedBox(height: 8),
              for (final e in o.listaEvidencias)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: corComunidade.withValues(alpha: 0.15),
                          child: Text(
                            (e.autor ?? '?').characters.first.toUpperCase(),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700, color: corComunidade),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(e.autor ?? 'Ciclista',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        if (e.criadoEm != null)
                          Text(_quando(e.criadoEm!),
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      ]),
                    ),
                    if (e.fotoUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          widget.c.urlDe(e.fotoUrl!),
                          height: 160,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    if (e.comentario != null)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text(e.comentario!)),
                  ]),
                ),
            ],

            const SizedBox(height: 12),
            Text(
              'O índice sobe com confirmações e evidências e desce com negações. '
              'A ocorrência é confirmada com pelo menos 5 ciclistas a favor e índice 60 ou mais.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Contagem extends StatelessWidget {
  const _Contagem(this.icone, this.texto);

  final IconData icone;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final cor = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icone, size: 18, color: cor),
      const SizedBox(width: 4),
      Text(texto, style: TextStyle(color: cor)),
    ]);
  }
}

class _BotaoVoto extends StatelessWidget {
  const _BotaoVoto({required this.texto, required this.icone, required this.marcado, this.aoTocar});

  final String texto;
  final IconData icone;
  final bool marcado;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final rotulo = Text(marcado ? '$texto (seu voto)' : texto);
    return marcado
        ? FilledButton.icon(onPressed: aoTocar, icon: Icon(icone), label: rotulo)
        : OutlinedButton.icon(onPressed: aoTocar, icon: Icon(icone), label: rotulo);
  }
}

/// Pede um comentário e/ou uma foto.
class _DialogoEvidencia extends StatefulWidget {
  const _DialogoEvidencia();

  @override
  State<_DialogoEvidencia> createState() => _DialogoEvidenciaState();
}

class _DialogoEvidenciaState extends State<_DialogoEvidencia> {
  final _texto = TextEditingController();
  Uint8List? _foto;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _escolherFoto(ImageSource origem) async {
    // reduzida para ficar bem abaixo do limite de 1,5 MB da API
    final arquivo = await ImagePicker().pickImage(source: origem, maxWidth: 1280, imageQuality: 70);
    if (arquivo == null) return;
    final bytes = await arquivo.readAsBytes();
    if (mounted) setState(() => _foto = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final pode = _foto != null || _texto.text.trim().isNotEmpty;

    return AlertDialog(
      title: const Text('Adicionar evidência'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _texto,
            maxLength: 300,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Comentário (opcional)',
              hintText: 'Ex.: buraco grande no meio da ciclofaixa',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (_foto != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_foto!, height: 140, width: double.infinity, fit: BoxFit.cover),
            ),
          Row(children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => _escolherFoto(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Câmera'),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: () => _escolherFoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galeria'),
              ),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: pode
              ? () => Navigator.pop(context, (
                    comentario: _texto.text.trim().isEmpty ? null : _texto.text.trim(),
                    foto: _foto,
                  ))
              : null,
          child: const Text('Enviar'),
        ),
      ],
    );
  }
}

/// "agora", "há 5 min", "há 3 h", "ontem", "há 4 dias".
String _quando(DateTime d) {
  final dif = DateTime.now().difference(d);
  if (dif.inMinutes < 1) return 'agora';
  if (dif.inMinutes < 60) return 'há ${dif.inMinutes} min';
  if (dif.inHours < 24) return 'há ${dif.inHours} h';
  if (dif.inDays == 1) return 'ontem';
  return 'há ${dif.inDays} dias';
}