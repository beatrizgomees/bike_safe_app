import 'dart:async';
import 'dart:typed_data';

import 'package:bikesafe_app/location/location_service.dart';
import 'package:bikesafe_app/models/acidente.dart';
import 'package:bikesafe_app/models/estacao.dart';
import 'package:bikesafe_app/models/ocorrencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'api_service.dart';
import 'models/resumo.dart';
import 'mqtt_service.dart';

class DashboardController extends ChangeNotifier {
  final _api = ApiService();
  late final MqttService _mqtt;

  final mapController = MapController();

  Resumo resumo = Resumo();
  List<Acidente> acidentes = [];         
  List<Estacao> estacoes = [];           
  Acidente? selecionado;
  String estado = 'conectando…';
  bool get aoVivo => estado == 'ao vivo';
  String? erroApi;
  int aba = 0; 
  final _protocolos = <String>{};
  EstacaoProxima? perto;
  String? erroLocal;
  bool buscandoLocal = false;
  List<Polyline> linhasCiclovia = [];
  List<Polyline> linhasCiclofaixa = [];
  List<Polyline> get ciclovias => [...linhasCiclovia, ...linhasCiclofaixa]; // se outro lugar ainda usa 
  Future<bool>? _estacoesCarregando;
  bool _descartado = false;


  // ------------------------------------------------- sistema de validação

  /// Ocorrências da comunidade (em validação e confirmadas).
  List<Ocorrencia> ocorrencias = [];

  Future<void> carregarOcorrencias() async {
    try {
      ocorrencias = await _api.ocorrencias();
      _avisar();
    } catch (_) {
      // sem a camada da comunidade o resto do app segue normal
    }
  }

  Future<Ocorrencia> detalheOcorrencia(int id) => _api.ocorrencia(id);

  /// [voto]: "confirma" ou "nega".
  Future<Ocorrencia> votar(int id, String voto) async {
    final o = await _api.votar(id, voto);
    unawaited(carregarOcorrencias()); // atualiza os marcadores do mapa
    return o;
  }

  Future<Ocorrencia> enviarEvidencia(int id, String? comentario, Uint8List? foto) async {
    final o = await _api.enviarEvidencia(id, comentario: comentario, foto: foto);
    unawaited(carregarOcorrencias());
    return o;
  }

  /// Endereço completo das fotos das evidências.
  String urlDe(String caminho) => _api.urlDe(caminho);

  Future<void> buscarEstacaoProxima() async {
    if (buscandoLocal) return;

    buscandoLocal = true;
    erroLocal = null;
    _avisar();

    try {
      final eu = await LocalizacaoService().posicaoAtual();

      if (estacoes.isEmpty) {
        final ok = await (_estacoesCarregando ??= _carregarEstacoes());
        _estacoesCarregando = null;

        if (!ok) {
          erroLocal = 'Não consegui carregar as estações. Verifique a conexão com o servidor.';
          return;
        }
      }

      perto = estacaoMaisProxima(eu, estacoes, acidentes);
      if (perto == null) erroLocal = 'Nenhuma estação de bike cadastrada.';
    } on ErroLocalizacao catch (e) {
      erroLocal = e.mensagem;
    } on TimeoutException {
      erroLocal = 'A localização demorou demais. Tente de novo em um lugar aberto.';
    } catch (_) {
      erroLocal = 'Não consegui obter sua localização.';
    } finally {
      buscandoLocal = false;
      _avisar();
    }
  }

  /// Carrega as estações da API. Devolve false se a chamada falhou.
  Future<bool> _carregarEstacoes() async {
    try {
      estacoes = await _api.estacoes();
      return true;
    } catch (_) {
      return false; // sem estações só o cartão é afetado; o resto do app segue
    }
  }

  void _avisar() {
    if (!_descartado) notifyListeners();
  }

  Future<void> iniciar() async {
    _mqtt = MqttService(
      aoAcidente: (e) => _adicionar(Acidente.deEvento(e), novo: true),
      aoReceberUltimos: (lista) {
        for (final e in lista.reversed) {
          _adicionar(Acidente.deEvento(e), novo: false);
        }
      },
      aoMudarEstado: (s) {
        estado = s;
        notifyListeners();
      },
    );

    // estações e localização em paralelo com o resto: o pedido de
    // permissão aparece assim que o usuário entra no app
    _estacoesCarregando = _carregarEstacoes();
    unawaited(buscarEstacaoProxima());
    unawaited(carregarOcorrencias());

    await _carregarHistorico();
    await _mqtt.conectar();
  }

  Future<void> _carregarHistorico() async {
    try {
      resumo = await _api.resumo();

      final trechos = await _api.ciclovias();
     linhasCiclovia = [
  for (final t in trechos)
    if (!t.ehCiclofaixa)
      Polyline(points: t.pontos, strokeWidth: 4, color: const Color(0xFF00796B)),
];
linhasCiclofaixa = [
  for (final t in trechos)
    if (t.ehCiclofaixa)
      Polyline(
        points: t.pontos,
        strokeWidth: 3,
        color: const Color(0xFF2563EB),
        pattern: StrokePattern.dashed(segments: const [10, 8]),
      ),
];

      final historico = await _api.acidentes();
      for (final a in historico.reversed) {
        _adicionar(a, novo: false, avisar: false);
      }

      erroApi = null;
    } catch (e) {
      erroApi = 'API indisponível: $e';
    }

    notifyListeners();
  }

  void _adicionar(Acidente a, {required bool novo, bool avisar = true}) {
    if (!_protocolos.add(a.protocolo)) return;   // já conhecido (histórico x tempo real)

    acidentes.insert(0, a);

    if (novo) {
      selecionado = a;
      _irPara(a);
      _atualizarResumo();
    }

    if (avisar) notifyListeners();
  }

  Future<void> _atualizarResumo() async {
    try {
      resumo = await _api.resumo();
      notifyListeners();
    } catch (_) {}
  }

  void selecionar(Acidente a) {
    selecionado = a;
    _irPara(a);
    notifyListeners();
  }

  void irParaAba(int i) {
    if (i == aba) return;
    aba = i;
    notifyListeners();
  }

  /// Seleciona o acidente e abre a aba do mapa nele.
  void verNoMapa(Acidente a) {
    aba = 1;
    selecionar(a);
  }

  void limparSelecao() {
    selecionado = null;
    notifyListeners();
  }

  void _irPara(Acidente a) {
    if (!a.temPosicao) return;

    try {
      mapController.move(a.ponto, 15);
    } catch (_) {
      // o mapa ainda não foi desenhado: a posição inicial já serve
    }
  }

  @override
  void dispose() {
    _descartado = true;
    _mqtt.desconectar();
    super.dispose();
  }
}