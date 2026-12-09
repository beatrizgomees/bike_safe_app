import 'dart:convert';
import 'dart:typed_data';

import 'package:bikesafe_app/models/reporte.dart' show Reporte;
import 'package:bikesafe_app/models/ocorrencia.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'config.dart';
import 'models/acidente.dart';
import 'models/estacao.dart';
import 'models/resumo.dart';
import 'models/trecho.dart';

/// Histórico: o que já está gravado no banco (via API). Também envia os reportes do app.
class ApiService {
  Future<dynamic> _get(String caminho) async {
    final resposta = await http
        .get(Uri.parse('${Config.apiUrl}$caminho'))
        .timeout(const Duration(seconds: 30));

    if (resposta.statusCode != 200) {
      throw Exception('API respondeu ${resposta.statusCode} em $caminho');
    }

    return jsonDecode(utf8.decode(resposta.bodyBytes));
  }

  /// POST com corpo JSON. Lança Exception com a mensagem da API quando ela recusa.
  Future<dynamic> _post(String caminho, Map<String, dynamic> corpo) async {
    final http.Response resposta;

    try {
      resposta = await http
          .post(
            Uri.parse('${Config.apiUrl}$caminho'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(corpo),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw Exception('Não consegui falar com o servidor (${Config.apiUrl}).');
    }

    dynamic dados;
    try {
      dados = jsonDecode(utf8.decode(resposta.bodyBytes));
    } catch (_) {}

    if (resposta.statusCode != 200 && resposta.statusCode != 201) {
      throw Exception(dados is Map && dados['erro'] != null
          ? '${dados['erro']}'
          : 'O servidor respondeu ${resposta.statusCode}.');
    }

    return dados;
  }

  /// PUT ou DELETE com a mesma checagem de erro do _post.
  Future<dynamic> _enviar(String metodo, String caminho, [Map<String, dynamic>? corpo]) async {
    final http.Response resposta;
    final uri = Uri.parse('${Config.apiUrl}$caminho');

    try {
      resposta = await (metodo == 'PUT'
              ? http.put(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(corpo))
              : http.delete(uri))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw Exception('Não consegui falar com o servidor (${Config.apiUrl}).');
    }

    dynamic dados;
    try {
      dados = jsonDecode(utf8.decode(resposta.bodyBytes));
    } catch (_) {}

    if (resposta.statusCode != 200) {
      throw Exception(dados is Map && dados['erro'] != null
          ? '${dados['erro']}'
          : 'O servidor respondeu ${resposta.statusCode}.');
    }

    return dados;
  }

  /// Edita um reporte seu. Só os campos informados mudam.
  /// Mudar o tipo faz o reporte trocar de ocorrência.
  Future<Reporte> editarReporte(int id, {String? tipo, String? descricao, String? endereco}) async =>
      Reporte.fromJson(Map<String, dynamic>.from(await _enviar('PUT', '/api/reportes/$id', {
        'dispositivo': Config.identificador,
        if (tipo != null) 'tipo': tipo,
        if (descricao != null) 'descricao': descricao,
        if (endereco != null) 'endereco': endereco,
      })));

  /// Apaga um reporte seu.
  Future<void> apagarReporte(int id) =>
      _enviar('DELETE', '/api/reportes/$id?dispositivo=${Uri.encodeQueryComponent(Config.identificador)}');

  /// Endereço completo de um caminho da API (usado nas fotos das evidências).
  String urlDe(String caminho) => '${Config.apiUrl}$caminho';

  /// Envia um reporte de acidente feito pelo usuário (POST /api/reportes).
  /// [tipo]: colisao, queda, atropelamento ou outro. A posição precisa estar no Recife.
  Future<Map<String, dynamic>> reportar({
    required String tipo,
    required double lat,
    required double lon,
    String? descricao,
    String? endereco,
  }) async {
    final http.Response resposta;

    try {
      resposta = await http
          .post(
            Uri.parse('${Config.apiUrl}/api/reportes'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'dispositivo': Config.identificador,
              'nome': Config.nome,
              'tipo': tipo,
              'lat': lat,
              'lon': lon,
              'endereco': endereco,
              if (descricao != null && descricao.isNotEmpty) 'descricao': descricao,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw Exception('Não consegui falar com o servidor (${Config.apiUrl}).');
    }

    dynamic dados;
    try {
      dados = jsonDecode(utf8.decode(resposta.bodyBytes));
    } catch (_) {}

    if (resposta.statusCode != 200 && resposta.statusCode != 201) {
      throw Exception(dados is Map && dados['erro'] != null
          ? '${dados['erro']}'
          : 'O servidor respondeu ${resposta.statusCode}.');
    }

    return dados is Map ? Map<String, dynamic>.from(dados) : <String, dynamic>{};
  }

  Future<Resumo> resumo() async =>
      Resumo.fromJson(Map<String, dynamic>.from(await _get('/api/resumo')));

  Future<List<Acidente>> acidentes({int limite = 500}) async {
    final lista = await _get('/api/acidentes?limite=$limite') as List;

    return [for (final a in lista) Acidente.deApi(Map<String, dynamic>.from(a))];
  }

  // ------------------------------------------------- sistema de validação

  String get _eu => Uri.encodeQueryComponent(Config.identificador);

  /// Ocorrências da comunidade (em validação e confirmadas), com o voto deste aparelho.
  Future<List<Ocorrencia>> ocorrencias() async => [
        for (final j in await _get('/api/ocorrencias?dispositivo=$_eu') as List)
          Ocorrencia.deJson(Map<String, dynamic>.from(j as Map)),
      ];

  /// Uma ocorrência com a lista de evidências.
  Future<Ocorrencia> ocorrencia(int id) async => Ocorrencia.deJson(
      Map<String, dynamic>.from(await _get('/api/ocorrencias/$id?dispositivo=$_eu')));

  /// [voto]: "confirma" ou "nega". Votar de novo troca o voto.
  Future<Ocorrencia> votar(int id, String voto) async => Ocorrencia.deJson(
      Map<String, dynamic>.from(await _post('/api/ocorrencias/$id/votos', {
        'dispositivo': Config.identificador,
        'voto': voto,
      })));

  /// Comentário e/ou foto (JPEG ou PNG, até 1,5 MB).
  Future<Ocorrencia> enviarEvidencia(int id, {String? comentario, Uint8List? foto}) async =>
      Ocorrencia.deJson(Map<String, dynamic>.from(await _post('/api/ocorrencias/$id/evidencias', {
        'dispositivo': Config.identificador,
        'nome': Config.nome,
        if (comentario != null && comentario.isNotEmpty) 'comentario': comentario,
        if (foto != null) 'foto': base64Encode(foto),
      })));

  Future<List<Estacao>> estacoes() async {
    final lista = await _get('/api/estacoes') as List;

    return [
      for (final e in lista) Estacao.fromJson(Map<String, dynamic>.from(e)),
    ].where((e) => e.temPosicao).toList();
  }

  Future<List<Trecho>> ciclovias() async =>
      Trecho.deGeoJson(Map<String, dynamic>.from(await _get('/api/ciclovias')));

  Future<List<Reporte>> reportes(String dispositivo) async {
    final lista = await _get('/api/reportes?dispositivo=${Uri.encodeQueryComponent(dispositivo)}')
        as List;

    return [for (final r in lista) Reporte.fromJson(Map<String, dynamic>.from(r))];
  }

  /// Lança uma Exception com a mensagem da API quando o reporte é recusado.
  Future<Reporte> enviarReporte({
    required String tipo,
    required LatLng ponto,
    String? descricao,
    String? endereco,
  }) async {
    final resposta = await http
        .post(
          Uri.parse('${Config.apiUrl}/api/reportes'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'dispositivo': Config.identificador,
            'nome': Config.nome,
            'tipo': tipo,
            'descricao': descricao,
            'endereco': endereco,
            'lat': ponto.latitude,
            'lon': ponto.longitude,
          }),
        )
        .timeout(const Duration(seconds: 30));

    final corpo = jsonDecode(utf8.decode(resposta.bodyBytes));

    if (resposta.statusCode != 201) {
      throw Exception(corpo is Map && corpo['erro'] != null
          ? corpo['erro']
          : 'API respondeu ${resposta.statusCode}');
    }

    return Reporte.fromJson(Map<String, dynamic>.from(corpo));
  }
}