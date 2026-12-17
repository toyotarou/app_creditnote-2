import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../collections/credit.dart';
import '../../extensions/extensions.dart';

/// ホーム画面の stacked_line_chart アイコンを押したときのダイアログの中身
/// 月ごとの使用金額（その月のクレジット金額の合計）を折れ線グラフにする（x 軸は年月、y 軸は金額）
/// app_invest_cost_history_link の rel_suuryou_line_chart_alert.dart と同じ作り（線のグラフと目盛りのグラフを重ねる・拡大ボタン）
class MonthlyCreditPriceLineChartAlert extends StatefulWidget {
  const MonthlyCreditPriceLineChartAlert({super.key, required this.creditList});

  final List<Credit> creditList;

  @override
  State<MonthlyCreditPriceLineChartAlert> createState() => _MonthlyCreditPriceLineChartAlertState();
}

class _MonthlyCreditPriceLineChartAlertState extends State<MonthlyCreditPriceLineChartAlert> {
  /// 線を引くグラフ（目盛りなし・タップで中身を出す）
  LineChartData graphData = LineChartData();

  /// 目盛りだけのグラフ（線なし）
  LineChartData graphData2 = LineChartData();

  List<FlSpot> _flspots = <FlSpot>[];

  /// グラフの点の順番 → 年月（yyyy-mm）
  List<String> _yearmonthList = <String>[];

  /// グラフの点の順番 → 使用金額
  List<int> _priceList = <int>[];

  /// 拡大モード（拡大中は、ピンチで拡大・指で移動できる）
  bool _zoomMode = false;

  final TransformationController _transformationController = TransformationController();

  /// 今の拡大率（拡大しても線が太くならないように、線の太さをこれで割る）
  double _currentScale = 1.0;

  /// y 軸の上と下
  int graphMin = 0;
  int graphMax = 0;

  ///
  @override
  void initState() {
    super.initState();

    _transformationController.addListener(_onTransformChanged);
  }

  ///
  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _transformationController.dispose();
    super.dispose();
  }

  ///
  void _onTransformChanged() {
    final double scale = _transformationController.value.getMaxScaleOnAxis();
    if (scale != _currentScale) {
      setState(() {
        _currentScale = scale;
      });
    }
  }

  ///
  @override
  Widget build(BuildContext context) {
    _setChartData();

    int total = 0;
    for (final int element in _priceList) {
      total += element;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'KiwiMaru', fontSize: 12, color: Colors.white),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.75),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      const Text('月ごとの使用金額'),
                      if (_yearmonthList.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Text('${_yearmonthList.first} 〜 ${_yearmonthList.last}'),
                            Text(
                              '${total.toString().toCurrency()}円',
                              style: const TextStyle(color: Colors.orangeAccent),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Divider(color: Colors.white.withOpacity(0.4), thickness: 5),
                // グラフも、角丸の半透明の黒の下敷きで囲む
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    clipBehavior: Clip.antiAlias,
                    padding: const EdgeInsets.fromLTRB(4, 16, 16, 16),
                    child: _flspots.isEmpty
                        ? const Center(child: Text('表示するデータがありません', style: TextStyle(color: Colors.grey)))
                        : _zoomMode
                            ? InteractiveViewer(
                                transformationController: _transformationController,
                                minScale: 1.0,
                                maxScale: 10.0,
                                child: AbsorbPointer(
                                  child: Stack(children: <Widget>[LineChart(graphData2), LineChart(graphData)]),
                                ),
                              )
                            : Stack(children: <Widget>[LineChart(graphData2), LineChart(graphData)]),
                  ),
                ),
                // グラフの黒い下敷きの下の右側：拡大のボタン
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    // 拡大中だけ、元の大きさに戻すボタンを出す
                    if (_zoomMode)
                      IconButton(
                        onPressed: () => setState(() {
                          _transformationController.value = Matrix4.identity();
                          _currentScale = 1.0;
                        }),
                        icon: const Icon(Icons.lock_reset),
                      ),
                    // 拡大モードの切り替え
                    IconButton(
                      onPressed: () {
                        setState(() {
                          _zoomMode = !_zoomMode;
                          if (!_zoomMode) {
                            _transformationController.value = Matrix4.identity();
                            _currentScale = 1.0;
                          }
                        });
                      },
                      icon: Icon(Icons.expand, color: _zoomMode ? Colors.yellowAccent : Colors.white),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// グラフのデータを作る
  void _setChartData() {
    // 年月ごとに金額を合計する
    final Map<String, int> priceMap = <String, int>{};
    for (final Credit element in widget.creditList) {
      final List<String> exDate = element.date.split('-');
      if (exDate.length > 1) {
        final String yearmonth = '${exDate[0]}-${exDate[1]}';
        priceMap[yearmonth] = (priceMap[yearmonth] ?? 0) + element.price;
      }
    }

    _yearmonthList = <String>[];
    _priceList = <int>[];
    _flspots = <FlSpot>[];

    if (priceMap.isEmpty) {
      return;
    }

    // 最初のデータの月から最後のデータの月まで、1か月ずつ並べる（データのない月は 0）
    final List<String> keys = priceMap.keys.toList()..sort();
    final List<String> exFirst = keys.first.split('-');
    final List<String> exLast = keys.last.split('-');
    final DateTime firstMonth = DateTime(exFirst[0].toInt(), exFirst[1].toInt());
    final DateTime lastMonth = DateTime(exLast[0].toInt(), exLast[1].toInt());

    for (DateTime month = firstMonth; !month.isAfter(lastMonth); month = DateTime(month.year, month.month + 1)) {
      final String yearmonth = month.yyyymm;
      _yearmonthList.add(yearmonth);
      _priceList.add(priceMap[yearmonth] ?? 0);
    }

    for (int i = 0; i < _priceList.length; i++) {
      _flspots.add(FlSpot(i.toDouble(), _priceList[i].toDouble()));
    }

    // y 軸：0 から、いちばん多い金額より少し上（10,000円単位で切り上げ）まで
    final int maxPrice = _priceList.reduce((int a, int b) => (a > b) ? a : b);
    graphMin = 0;
    graphMax = ((maxPrice * 1.1) / 10000).ceil() * 10000;
    if (graphMax == 0) {
      graphMax = 10000;
    }

    // 点が1つだけのときは、x 軸の幅が 0 にならないようにする
    final double maxX = (_flspots.length == 1) ? 1 : _flspots.length.toDouble() - 1;

    graphData = LineChartData(
      minX: 0,
      maxX: maxX,
      minY: graphMin.toDouble(),
      maxY: graphMax.toDouble(),

      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          tooltipRoundedRadius: 2,
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipColor: (LineBarSpot touchedSpot) => Colors.blueGrey.withOpacity(0.3),
          getTooltipItems: (List<LineBarSpot> touchedSpots) {
            return touchedSpots.map((LineBarSpot s) {
              final int x = s.x.toInt();
              if (x < 0 || x >= _yearmonthList.length) {
                return null;
              }

              return LineTooltipItem(
                '${_yearmonthList[x]}\n',
                const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                textAlign: TextAlign.left,
                children: <TextSpan>[
                  TextSpan(
                    text: '${_priceList[x].toString().toCurrency()}円',
                    style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
                  ),
                ],
              );
            }).toList();
          },
        ),
      ),

      // 年が変わるところに、ピンクの縦の線を引く。月が変わるところと、横の線（10,000円ごと）はうすい白
      gridData: FlGridData(
        verticalInterval: 1,
        horizontalInterval: 10000,
        getDrawingVerticalLine: (double value) {
          final int idx = value.toInt();
          if (idx <= 0 || idx >= _yearmonthList.length) {
            return const FlLine(color: Colors.transparent, strokeWidth: 1);
          }

          if (_yearmonthList[idx].substring(0, 4) != _yearmonthList[idx - 1].substring(0, 4)) {
            return FlLine(color: const Color(0xFFFBB6CE).withOpacity(0.3), strokeWidth: 3);
          }

          // 月が変わるところには、うすい白の縦の線を引く
          return FlLine(color: Colors.white.withOpacity(0.12), strokeWidth: 1);
        },
        getDrawingHorizontalLine: (double value) => FlLine(color: Colors.white.withOpacity(0.1), strokeWidth: 1),
      ),

      titlesData: const FlTitlesData(show: false),
      borderData: FlBorderData(show: false),

      lineBarsData: <LineChartBarData>[
        LineChartBarData(
          spots: _flspots,
          color: Colors.orangeAccent,
          dotData: FlDotData(
            getDotPainter: (FlSpot spot, double percent, LineChartBarData bar, int index) =>
                FlDotCirclePainter(radius: 2 / _currentScale, color: Colors.orangeAccent),
          ),
          barWidth: 1.5 / _currentScale,
        ),
      ],
    );

    // 目盛りだけのグラフ（左に金額、下に年）
    graphData2 = LineChartData(
      minX: 0,
      maxX: maxX,
      minY: graphMin.toDouble(),
      maxY: graphMax.toDouble(),
      borderData: FlBorderData(show: false),
      lineTouchData: const LineTouchData(enabled: false),
      gridData: const FlGridData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),

        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 60,
            // 金額の目盛りは 10,000円ごと
            interval: 10000,
            getTitlesWidget: (double value, TitleMeta meta) {
              if (value == graphMax) {
                return const SizedBox();
              }
              return SideTitleWidget(
                space: 4,
                axisSide: AxisSide.left,
                child: Text(value.toInt().toString().toCurrency(), style: const TextStyle(fontSize: 10)),
              );
            },
          ),
        ),

        // 下は、その年の最初の点のところに年を出す
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            interval: 1,
            getTitlesWidget: (double value, TitleMeta meta) {
              final int idx = value.toInt();
              if (value != idx.toDouble() || idx < 0 || idx >= _yearmonthList.length) {
                return const SizedBox();
              }

              final String year = _yearmonthList[idx].substring(0, 4);
              if (idx > 0 && _yearmonthList[idx - 1].substring(0, 4) == year) {
                return const SizedBox();
              }

              return SideTitleWidget(
                space: 4,
                axisSide: AxisSide.bottom,
                child: Text(year, style: const TextStyle(fontSize: 10)),
              );
            },
          ),
        ),
      ),
      lineBarsData: <LineChartBarData>[],
    );

    // 線のグラフも、目盛りのグラフと同じ場所に描くように、左と下の幅をあけておく（中身は出さない）
    graphData = graphData.copyWith(
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 60,
            getTitlesWidget: (double value, TitleMeta meta) => const SizedBox(),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            getTitlesWidget: (double value, TitleMeta meta) => const SizedBox(),
          ),
        ),
      ),
    );
  }
}
