import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// Um problema reportado pela comunidade e já confirmado por vários ciclistas.
/// A API só devolve ocorrências confirmadas por pelo menos 5 aparelhos diferentes.
class ReporteComunidade {
  ReporteComunidade({
    required this.tipo,
    required this.lat,
    required this.lon,
    required this.confirmacoes,
    required this.reportes,
    this.endereco,
    this.primeiroEm,
    this.ultimoEm,
  });

  factory ReporteComunidade.deJson(Map<String, dynamic> j) => ReporteComunidade(
        tipo: j['tipo'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        confirmacoes: (j['confirmacoes'] as num).toInt(),
        reportes: (j['reportes'] as num?)?.toInt() ?? (j['confirmacoes'] as num).toInt(),
        endereco: j['endereco'] as String?,
        primeiroEm: DateTime.tryParse('${j['primeiro_em']}')?.toLocal(),
        ultimoEm: DateTime.tryParse('${j['ultimo_em']}')?.toLocal(),
      );

  final String tipo;
  final double lat;
  final double lon;
  final int confirmacoes; // ciclistas (aparelhos) diferentes
  final int reportes;     // total de reportes, contando repetições
  final String? endereco;
  final DateTime? primeiroEm;
  final DateTime? ultimoEm;

  LatLng get ponto => LatLng(lat, lon);

  String get rotulo => _rotulos[tipo] ?? 'Outro problema';
  IconData get icone => _icones[tipo] ?? Icons.report_problem_outlined;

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
