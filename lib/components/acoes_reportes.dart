import 'package:flutter/material.dart';

/// Tipos aceitos pela API, com o nome mostrado ao usuário.
const tiposReporte = {
  'colisao': 'Colisão',
  'queda': 'Queda',
  'atropelamento': 'Atropelamento',
  'quase_acidente': 'Quase acidente',
  'buraco': 'Buraco',
  'alagamento': 'Alagamento',
  'obstrucao': 'Obstrução',
  'iluminacao': 'Iluminação ruim',
  'sinalizacao': 'Sinalização ruim',
  'outro': 'Outro problema',
};

/// O que o usuário escolheu no editor.
typedef EdicaoReporte = ({String tipo, String? descricao, String? endereco});

/// Menu com "Editar" e "Apagar" para um reporte do próprio usuário.
/// [aoEditar] e [aoApagar] chamam a API; o menu mostra o erro se ela recusar.
Future<void> mostrarAcoesReporte(
  BuildContext context, {
  required String tipo,
  String? descricao,
  String? endereco,
  required Future<void> Function(EdicaoReporte) aoEditar,
  required Future<void> Function() aoApagar,
}) async {
  final acao = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: const Text('Editar reporte'),
          onTap: () => Navigator.pop(context, 'editar'),
        ),
        ListTile(
          leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
          title: Text('Apagar reporte',
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
          onTap: () => Navigator.pop(context, 'apagar'),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );

  if (!context.mounted || acao == null) return;

  if (acao == 'editar') {
    final edicao = await showDialog<EdicaoReporte>(
      context: context,
      builder: (_) => _EditorReporte(tipo: tipo, descricao: descricao, endereco: endereco),
    );
    if (edicao != null && context.mounted) {
      await _executar(context, () => aoEditar(edicao), 'Reporte atualizado.');
    }
  } else {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Apagar reporte?'),
        content: const Text(
            'Ele deixa de contar na ocorrência da comunidade. Isso não pode ser desfeito.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmar == true && context.mounted) {
      await _executar(context, aoApagar, 'Reporte apagado.');
    }
  }
}

Future<void> _executar(BuildContext context, Future<void> Function() acao, String sucesso) async {
  final mensageiro = ScaffoldMessenger.of(context);
  try {
    await acao();
    mensageiro.showSnackBar(SnackBar(content: Text(sucesso)));
  } catch (e) {
    mensageiro.showSnackBar(
        SnackBar(content: Text('${e is Exception ? e.toString().replaceFirst('Exception: ', '') : e}')));
  }
}

class _EditorReporte extends StatefulWidget {
  const _EditorReporte({required this.tipo, this.descricao, this.endereco});

  final String tipo;
  final String? descricao;
  final String? endereco;

  @override
  State<_EditorReporte> createState() => _EditorReporteState();
}

class _EditorReporteState extends State<_EditorReporte> {
  late String _tipo = tiposReporte.containsKey(widget.tipo) ? widget.tipo : 'outro';
  late final _descricao = TextEditingController(text: widget.descricao ?? '');
  late final _endereco = TextEditingController(text: widget.endereco ?? '');

  @override
  void dispose() {
    _descricao.dispose();
    _endereco.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar reporte'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: _tipo,
            decoration: const InputDecoration(labelText: 'Tipo', border: OutlineInputBorder()),
            items: [
              for (final t in tiposReporte.entries)
                DropdownMenuItem(value: t.key, child: Text(t.value)),
            ],
            onChanged: (v) => setState(() => _tipo = v ?? _tipo),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descricao,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _endereco,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Endereço', border: OutlineInputBorder()),
          ),
          if (_tipo != widget.tipo)
            Text(
              'Ao mudar o tipo, o reporte passa para a ocorrência desse tipo no mesmo local.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            tipo: _tipo,
            descricao: _descricao.text.trim(),
            endereco: _endereco.text.trim(),
          )),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}