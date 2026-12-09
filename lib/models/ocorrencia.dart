import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// Um problema reportado pela comunidade (buraco, alagamento...) com o resultado
/// do sistema de validação: índice de confiabilidade (0 a 100) e estado.
class Ocorrencia {
  Ocorrencia({
    required this.id,
    required this.tipo,
    required this.lat,
    required this.lon,
    required this.indice,
    required this.nivel,
    required this.estado,
    required this.confirmacoes,
    required this.negacoes,
    required this.evidencias,
    this.endereco,
    this.ultimoApoioEm,
    this.meuVoto,
    this.reportadoPor,
    this.reportantes = 0,
    this.listaEvidencias = const [],
  });

  factory Ocorrencia.deJson(Map<String, dynamic> j) => Ocorrencia(
        id: (j['id'] as num).toInt(),
        tipo: j['tipo'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        indice: (j['indice'] as num).toInt(),
        nivel: j['nivel'] as String,
        estado: j['estado'] as String,
        confirmacoes: (j['confirmacoes'] as num).toInt(),
        negacoes: (j['negacoes'] as num).toInt(),
        evidencias: (j['evidencias'] as num).toInt(),
        endereco: j['endereco'] as String?,
        ultimoApoioEm: DateTime.tryParse('${j['ultimo_apoio_em']}')?.toLocal(),
        meuVoto: j['meu_voto'] as String?,
        reportadoPor: j['reportado_por'] as String?,
        reportantes: (j['reportantes'] as num?)?.toInt() ?? 0,
        listaEvidencias: [
          for (final e in (j['lista_evidencias'] as List?) ?? const [])
            Evidencia.deJson(Map<String, dynamic>.from(e as Map)),
        ],
      );

  final int id;
  final String tipo;
  final double lat;
  final double lon;
  final int indice;            // 0 a 100
  final String nivel;          // alta | media | baixa
  final String estado;         // confirmada | em_validacao
  final int confirmacoes;      // ciclistas que reportaram ou confirmaram
  final int negacoes;
  final int evidencias;
  final String? endereco;
  final DateTime? ultimoApoioEm;
  final String? meuVoto;       // confirma | nega | reportou | null
  final String? reportadoPor;  // nome da conta que reportou primeiro
  final int reportantes;       // quantos ciclistas reportaram
  final List<Evidencia> listaEvidencias; // só vem no detalhe

  LatLng get ponto => LatLng(lat, lon);
  bool get confirmada => estado == 'confirmada';

  String get rotulo => _rotulos[tipo] ?? 'Outro problema';
  IconData get icone => _icones[tipo] ?? Icons.report_problem_outlined;

  /// "Reportado por Ana", "Reportado por Ana e mais 2 ciclistas" ou null.
  String? get textoReportadoPor {
    if (reportadoPor == null) return null;
    final outros = reportantes - 1;
    if (outros <= 0) return 'Reportado por $reportadoPor';
    return 'Reportado por $reportadoPor e mais $outros ciclista${outros > 1 ? 's' : ''}';
  }

  String get rotuloNivel => switch (nivel) {
        'alta' => 'alta',
        'media' => 'média',
        _ => 'baixa',
      };

  static const _rotulos = {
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

  static const _icones = {
    'colisao': Icons.car_crash_outlined,
    'queda': Icons.pedal_bike,
    'atropelamento': Icons.directions_walk,
    'quase_acidente': Icons.warning_amber_rounded,
    'buraco': Icons.circle_outlined,
    'alagamento': Icons.water_drop_outlined,
    'obstrucao': Icons.block,
    'iluminacao': Icons.lightbulb_outline,
    'sinalizacao': Icons.signpost_outlined,
    'outro': Icons.report_problem_outlined,
  };
}

class Evidencia {
  Evidencia({required this.id, this.autor, this.comentario, this.fotoUrl, this.criadoEm});

  factory Evidencia.deJson(Map<String, dynamic> j) => Evidencia(
        id: (j['id'] as num).toInt(),
        autor: j['autor'] as String?,
        comentario: j['comentario'] as String?,
        fotoUrl: j['foto_url'] as String?, // caminho relativo: /api/evidencias/<id>/foto
        criadoEm: DateTime.tryParse('${j['criado_em']}')?.toLocal(),
      );

  final int id;
  final String? autor;
  final String? comentario;
  final String? fotoUrl;
  final DateTime? criadoEm;
}