import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:isar_community/isar.dart';

import '../collections/config.dart';
import '../collections/credit.dart';
import '../collections/credit_detail.dart';
import '../collections/credit_item.dart';
import '../collections/subscription_item.dart';
import '../extensions/extensions.dart';
import '../repository/credit_details_repository.dart';
import '../repository/credit_items_repository.dart';
import '../repository/credits_repository.dart';
import '../repository/subscription_items_repository.dart';
import '../state/app_params/app_params_notifier.dart';
import '../state/app_params/app_params_response_state.dart';
import 'components/categories_price_tab_alert.dart';
import 'components/config_setting_alert.dart';
import 'components/credit_detail_edit_alert.dart';
import 'components/credit_detail_input_alert.dart';
import 'components/credit_input_alert.dart';
import 'components/credit_item_input_alert.dart';
import 'components/csv_data/data_export_alert.dart';
import 'components/csv_data/data_import_alert.dart';
import 'components/download_data_list_alert.dart';
import 'components/monthly_credit_item_list_alert.dart';
import 'components/monthly_credit_price_line_chart_alert.dart';
import 'components/parts/back_ground_image.dart';
import 'components/parts/credit_dialog.dart';
import 'components/parts/error_dialog.dart';
import 'components/parts/menu_head_icon.dart';
import 'components/same_item_list_alert.dart';
import 'components/table_data_delete_alert.dart';
import 'components/yearly_credit_category_tab_alert.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.isar});

  final Isar isar;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  List<Config>? configList = <Config>[];

  Map<String, String> settingConfigMap = <String, String>{};

  List<Credit>? creditList = <Credit>[];

  List<CreditItem>? creditItemList = <CreditItem>[];

  List<CreditDetail>? creditDetailList = <CreditDetail>[];

  /// 年月ごとのScrollController（build毎に生成せず使い回す）
  final Map<String, ScrollController> _scrollControllerMap = <String, ScrollController>{};

  /// 年月 -> Credit一覧（build内の全件走査をやめるための索引）
  Map<String, List<Credit>> _creditListByYearmonth = <String, List<Credit>>{};

  /// 年月 -> creditDate/creditPriceが空のCreditDetail一覧
  Map<String, List<CreditDetail>> _blankCreditDetailListByYearmonth = <String, List<CreditDetail>>{};

  /// 'creditDate|creditPrice' -> CreditDetail一覧（creditDetailDate順）
  Map<String, List<CreditDetail>> _creditDetailListByCreditKey = <String, List<CreditDetail>>{};

  /// DB変更監視
  final List<StreamSubscription<void>> _isarWatchSubscriptions = <StreamSubscription<void>>[];

  Timer? _reloadTimer;

  /// 年月一覧（メイン画面）のScrollController（リフレッシュ時に最上部へ戻すため）
  final ScrollController _yearmonthListScrollController = ScrollController();

  /// 年ボタンで選んだ年
  int? _selectedYear;

  /// 年 -> その年の最初の行の目印（年ボタンでここまでスクロールする）
  final Map<int, GlobalKey> _yearFirstRowKeyMap = <int, GlobalKey>{};

  List<String> selectedYearmonthList = <String>[];

  List<SubscriptionItem>? subscriptionItemList = <SubscriptionItem>[];

  bool allSameNumFlag = false;

  bool isEndDrawerOpen = false;

  ///
  @override
  void initState() {
    super.initState();

    _init();

    /// 以前はbuildの度に_initを呼び、setState→build→_init…と無限にDB読込・再描画を繰り返していた。
    /// DBに変更があった時だけ再読込する方式に変更（ダイアログでの登録・削除・インポートも反映される）。
    _isarWatchSubscriptions.addAll(<StreamSubscription<void>>[
      widget.isar.configs.watchLazy().listen((_) => _scheduleReload()),
      widget.isar.credits.watchLazy().listen((_) => _scheduleReload()),
      widget.isar.creditItems.watchLazy().listen((_) => _scheduleReload()),
      widget.isar.creditDetails.watchLazy().listen((_) => _scheduleReload()),
      widget.isar.subscriptionItems.watchLazy().listen((_) => _scheduleReload()),
    ]);
  }

  ///
  @override
  void dispose() {
    for (final StreamSubscription<void> element in _isarWatchSubscriptions) {
      element.cancel();
    }

    _reloadTimer?.cancel();

    for (final ScrollController element in _scrollControllerMap.values) {
      element.dispose();
    }

    _yearmonthListScrollController.dispose();

    super.dispose();
  }

  /// 連続した書き込み（インポート等）で何度も再読込しないようにまとめる
  void _scheduleReload() {
    _reloadTimer?.cancel();

    _reloadTimer = Timer(const Duration(milliseconds: 100), _init);
  }

  ///
  Future<void> _init() async {
    final List<Object?> results = await Future.wait(<Future<Object?>>[
      widget.isar.configs.where().findAll(),
      CreditsRepository().getCreditList(isar: widget.isar),
      CreditItemsRepository().getCreditItemList(isar: widget.isar),
      CreditDetailsRepository().getCreditDetailList(isar: widget.isar),
      SubscriptionItemsRepository().getSubscriptionItemList(isar: widget.isar),
    ]);

    if (!mounted) {
      return;
    }

    setState(() {
      final List<Config> getConfigs = results[0]! as List<Config>;

      configList = getConfigs;

      for (final Config element in getConfigs) {
        settingConfigMap[element.configKey] = element.configValue;
      }

      creditList = results[1] as List<Credit>?;

      creditItemList = results[2] as List<CreditItem>?;

      creditDetailList = results[3] as List<CreditDetail>?;

      subscriptionItemList = results[4] as List<SubscriptionItem>?;

      _makeIndexMaps();
    });
  }

  /// 年月一覧の描画で使う索引を、データ読込時に1回だけ作る
  void _makeIndexMaps() {
    final Map<String, List<Credit>> creditListByYearmonth = <String, List<Credit>>{};
    creditList?.forEach((Credit element) {
      final List<String> exDate = element.date.split('-');
      if (exDate.length > 1) {
        (creditListByYearmonth['${exDate[0]}-${exDate[1]}'] ??= <Credit>[]).add(element);
      }
    });

    final Map<String, List<CreditDetail>> blankCreditDetailListByYearmonth = <String, List<CreditDetail>>{};
    final Map<String, List<CreditDetail>> creditDetailListByCreditKey = <String, List<CreditDetail>>{};
    creditDetailList?.forEach((CreditDetail element) {
      if (element.creditDate == '' && element.creditPrice == '') {
        (blankCreditDetailListByYearmonth[element.yearmonth] ??= <CreditDetail>[]).add(element);
      }

      (creditDetailListByCreditKey['${element.creditDate}|${element.creditPrice}'] ??= <CreditDetail>[]).add(element);
    });

    for (final List<CreditDetail> element in creditDetailListByCreditKey.values) {
      element.sort((CreditDetail a, CreditDetail b) => a.creditDetailDate.compareTo(b.creditDetailDate));
    }

    /// 同数チェック：詳細の入力数（日付・分類・金額・説明）が揃っていないクレジットが1件でもあればfalse
    /// （以前は初期値falseのまま一度もtrueにならず、常にfalseだった）
    bool sameNumFlagAll = true;
    creditList?.forEach((Credit credit) {
      int dateCount = 0;
      int itemCount = 0;
      int priceCount = 0;
      int descriptionCount = 0;

      for (final CreditDetail element
          in creditDetailListByCreditKey['${credit.date}|${credit.price}'] ?? <CreditDetail>[]) {
        if (element.creditDetailDate != '') {
          dateCount++;
        }
        if (element.creditDetailItem != '') {
          itemCount++;
        }
        if (element.creditDetailPrice != 0) {
          priceCount++;
        }
        if (element.creditDetailDescription != '') {
          descriptionCount++;
        }
      }

      if (<int>{dateCount, itemCount, priceCount, descriptionCount}.length > 1) {
        sameNumFlagAll = false;
      }
    });
    allSameNumFlag = sameNumFlagAll;

    _creditListByYearmonth = creditListByYearmonth;
    _blankCreditDetailListByYearmonth = blankCreditDetailListByYearmonth;
    _creditDetailListByCreditKey = creditDetailListByCreditKey;
  }

  ///
  ScrollController _getScrollController(String yearmonth) =>
      _scrollControllerMap.putIfAbsent(yearmonth, () => ScrollController());

  ///
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      body: Stack(
        children: <Widget>[
          const BackGroundImage(),
          Container(
            width: context.screenSize.width,
            height: context.screenSize.height,
            decoration: BoxDecoration(color: Colors.black.withOpacity(0.7)),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                Container(
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.1)),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      const Text('Credit Note'),
                      Row(
                        children: <Widget>[
                          /// リフレッシュ：DBを読み直して一覧を描き直す
                          IconButton(
                            onPressed: () {
                              /// 最上部へ戻すので、年ボタンの選択も外す
                              setState(() => _selectedYear = null);

                              _init();

                              /// 画面最上部へスクロール
                              if (_yearmonthListScrollController.hasClients) {
                                _yearmonthListScrollController.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOut,
                                );
                              }
                            },
                            icon: Icon(Icons.refresh, color: Colors.greenAccent.withOpacity(0.4), size: 20),
                          ),

                          /// 月ごとの使用金額の折れ線グラフ
                          IconButton(
                            onPressed: () {
                              CreditDialog(
                                context: context,
                                widget: MonthlyCreditPriceLineChartAlert(creditList: creditList ?? <Credit>[]),
                              );
                            },
                            icon: Icon(Icons.stacked_line_chart, color: Colors.greenAccent.withOpacity(0.4), size: 20),
                          ),
                          IconButton(
                            onPressed: () {
                              if (creditDetailList!.isNotEmpty) {
                                CreditDialog(
                                  context: context,
                                  widget: YearlyCreditCategoryTabAlert(
                                    isar: widget.isar,
                                    creditItemList: creditItemList,
                                    creditDetailList: creditDetailList,
                                    selectedYearmonthList: selectedYearmonthList,
                                  ),
                                );
                              } else {
                                // ignore: always_specify_types
                                Future.delayed(
                                  Duration.zero,
                                  () {
                                    return error_dialog(
                                        // ignore: use_build_context_synchronously
                                        context: context,
                                        title: '表示できません。',
                                        content: '表示するデータが存在しません。');
                                  },
                                );
                              }
                            },
                            icon: Icon(Icons.list, color: Colors.greenAccent.withOpacity(0.4), size: 20),
                          ),
                          IconButton(
                            onPressed: () => _scaffoldKey.currentState!.openDrawer(),
                            icon: Icon(Icons.settings, color: Colors.greenAccent.withOpacity(0.4), size: 20),
                          ),
                        ],
                      )
                    ],
                  ),
                ),

                /// 年ボタン（白いベルトの下）
                if (settingConfigMap['start_yearmonth'] != null) _displayYearButtonList(),
                if (settingConfigMap['start_yearmonth'] != null) ...<Widget>[Expanded(child: _displayYearmonthList())],
              ],
            ),
          ),
        ],
      ),
      drawer: _dispDrawer(),
      endDrawer: _dispEndDrawer(),
      onEndDrawerChanged: (bool isOpen) {
        if (!isOpen) {
          ref.read(appParamProvider.notifier).setHomeListSelectedYearmonth(yearmonth: '');
        }
      },
    );
  }

  ///
  Widget _dispDrawer() {
    return Drawer(
      backgroundColor: Colors.blueGrey.withOpacity(0.2),
      child: Container(
        padding: const EdgeInsets.only(left: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 60),
            GestureDetector(
              onTap: () {
                final Map<String, List<CreditDetail>> creditItemCountMap = <String, List<CreditDetail>>{};
                creditDetailList?.forEach(
                    (CreditDetail element) => creditItemCountMap[element.creditDetailItem] = <CreditDetail>[]);
                creditDetailList
                    ?.forEach((CreditDetail element) => creditItemCountMap[element.creditDetailItem]?.add(element));

                CreditDialog(
                  context: context,
                  widget: ConfigSettingAlert(isar: widget.isar, creditItemCountMap: creditItemCountMap),
                );
              },
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Text('設定'),
                    ),
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: () {
                final Map<String, List<CreditDetail>> creditItemCountMap = <String, List<CreditDetail>>{};
                creditDetailList?.forEach(
                    (CreditDetail element) => creditItemCountMap[element.creditDetailItem] = <CreditDetail>[]);
                creditDetailList
                    ?.forEach((CreditDetail element) => creditItemCountMap[element.creditDetailItem]?.add(element));

                CreditDialog(
                  context: context,
                  widget: CreditItemInputAlert(
                      isar: widget.isar,
                      creditItemList: creditItemList ?? <CreditItem>[],
                      creditItemCountMap: creditItemCountMap),
                );
              },
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Text('分類アイテム管理'),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: Colors.white.withOpacity(0.4), thickness: 5),
            GestureDetector(
              onTap: () {
                CreditDialog(
                  context: context,
                  clearBarrierColor: true,
                  widget: DownloadDataListAlert(
                    isar: widget.isar,
                    selectedYearmonthList: selectedYearmonthList,
                    creditList: creditList ?? <Credit>[],
                    creditDetailList: creditDetailList ?? <CreditDetail>[],
                    allSameNumFlag: allSameNumFlag,
                    creditItemList: creditItemList ?? <CreditItem>[],
                  ),
                );
              },
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('整形データダウンロード'),
                          Text(
                            '（このファイルはインポートできません。）',
                            style: TextStyle(fontSize: 10, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: Colors.white.withOpacity(0.4), thickness: 1),
            GestureDetector(
              onTap: () {
                CreditDialog(context: context, widget: DataExportAlert(isar: widget.isar));
              },
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Text('データエクスポート'),
                    ),
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: () {
                CreditDialog(context: context, widget: DataImportAlert(isar: widget.isar));
              },
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Text('データインポート'),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: Colors.white.withOpacity(0.4), thickness: 5),
            GestureDetector(
              onTap: () => CreditDialog(context: context, widget: TableDataDeleteAlert(isar: widget.isar)),
              child: Row(
                children: <Widget>[
                  const MenuHeadIcon(),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                      margin: const EdgeInsets.all(5),
                      child: const Text('テーブルデータ削除'),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: Colors.white.withOpacity(0.4), thickness: 5),
          ],
        ),
      ),
    );
  }

  ///
  Widget _dispEndDrawer() {
    final String homeListSelectedYearmonth =
        ref.watch(appParamProvider.select((AppParamsResponseState value) => value.homeListSelectedYearmonth));

    //===============================
    int sum = 0;
    final List<Credit> creList = <Credit>[];
    creditList?.forEach((Credit element) {
      final List<String> exDate = element.date.split('-');
      if (homeListSelectedYearmonth == '${exDate[0]}-${exDate[1]}') {
        sum += element.price;
        creList.add(element);
      }
    });
    //===============================

    final List<String> subscriptionItems = <String>[];
    subscriptionItemList?.forEach((SubscriptionItem element) => subscriptionItems.add(element.name));

    int subscriptionTotal = 0;
    creditDetailList!
        .where((CreditDetail element) => element.yearmonth == homeListSelectedYearmonth)
        .toList()
        .forEach((CreditDetail element) {
      if (subscriptionItems.contains(element.creditDetailDescription)) {
        subscriptionTotal += element.creditDetailPrice;
      }
    });

    return Drawer(
      backgroundColor: Colors.blueGrey.withOpacity(0.2),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 60),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(homeListSelectedYearmonth),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(sum.toString().toCurrency()),
                    Text(subscriptionTotal.toString().toCurrency(), style: const TextStyle(color: Colors.yellowAccent)),
                  ],
                ),
              ],
            ),
            Divider(color: Colors.white.withOpacity(0.4), thickness: 5),
            Expanded(child: _displayCreditDetailList()),
          ],
        ),
      ),
    );
  }

  ///
  Widget _displayCreditDetailList() {
    final List<Widget> list = <Widget>[];

    final String homeListSelectedYearmonth =
        ref.watch(appParamProvider.select((AppParamsResponseState value) => value.homeListSelectedYearmonth));

    final Map<String, List<CreditDetail>> categoriesPriceMap = <String, List<CreditDetail>>{};

    final Map<String, String> creditItemColorMap = <String, String>{};
    creditItemList?.forEach((CreditItem element) {
      creditItemColorMap[element.name] = element.color;

      categoriesPriceMap[element.name] = <CreditDetail>[];
    });

    final List<String> subscriptionItems = <String>[];
    subscriptionItemList?.forEach((SubscriptionItem element) => subscriptionItems.add(element.name));

    if (creditDetailList != null) {
      /// 複数条件でソートする
      creditDetailList!.where((CreditDetail element) => element.yearmonth == homeListSelectedYearmonth).toList()
        ..sort((CreditDetail a, CreditDetail b) {
          final int result = a.creditDetailDate.compareTo(b.creditDetailDate);
          if (result != 0) {
            return result;
          }
          return -1 * a.creditDetailPrice.compareTo(b.creditDetailPrice);
        })
        ..forEach((CreditDetail element) {
          final String? lineColor = (creditItemColorMap[element.creditDetailItem] != null &&
                  creditItemColorMap[element.creditDetailItem] != '')
              ? creditItemColorMap[element.creditDetailItem]
              : '0xffffffff';

          final Color subscriptionColor =
              (subscriptionItems.contains(element.creditDetailDescription)) ? Colors.yellowAccent : Colors.white;

          list.add(Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.3)))),
            child: Slidable(
              endActionPane: ActionPane(
                motion: const ScrollMotion(),
                children: <Widget>[
                  SlidableAction(
                    onPressed: (_) {
                      CreditDialog(
                        context: context,
                        widget: SameItemListAlert(
                          isar: widget.isar,
                          creditDetail: element,
                          creditDetailList: creditDetailList,
                          creditItemList: creditItemList ?? <CreditItem>[],
                          subscriptionItemList: subscriptionItemList ?? <SubscriptionItem>[],
                        ),
                      );
                    },
                    backgroundColor: Colors.transparent,
                    foregroundColor: Colors.greenAccent.withOpacity(0.4),
                    icon: Icons.list,
                    padding: EdgeInsets.zero,
                  ),
                  SlidableAction(
                    onPressed: (_) {
                      CreditDialog(
                        context: context,
                        widget: CreditDetailEditAlert(
                            isar: widget.isar,
                            creditDetail: element,
                            creditItemList: creditItemList ?? <CreditItem>[],
                            from: 'HomeScreen'),
                      );
                    },
                    backgroundColor: Colors.transparent,
                    foregroundColor: Colors.greenAccent.withOpacity(0.4),
                    icon: Icons.edit,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(element.creditDetailDate, style: TextStyle(color: subscriptionColor)),
                      Text(element.creditDetailDescription,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: subscriptionColor)),
                    ],
                  )),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(element.creditDetailPrice.toString().toCurrency(),
                          style: TextStyle(color: subscriptionColor)),
                      Container(
                        width: context.screenSize.width / 6,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: Color(lineColor!.toInt()).withOpacity(0.2), borderRadius: BorderRadius.circular(10)),
                        child: FittedBox(
                            child: Text(element.creditDetailItem,
                                style: TextStyle(fontSize: 10, color: subscriptionColor))),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  Icon(Icons.arrow_back_ios_sharp, color: Colors.white.withOpacity(0.3)),
                ],
              ),
            ),
          ));

          categoriesPriceMap[element.creditDetailItem]?.add(element);
        });

      final List<Widget> list2 = <Widget>[];
      creditItemList?.forEach((CreditItem element) {
        if (categoriesPriceMap[element.name] != null) {
          final String? lineColor = (creditItemColorMap[element.name] != null && creditItemColorMap[element.name] != '')
              ? creditItemColorMap[element.name]
              : '0xffffffff';

          int sum = 0;
          categoriesPriceMap[element.name]?.forEach((CreditDetail element2) => sum += element2.creditDetailPrice);

          if (sum > 0) {
            list2.add(Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.3)))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  GestureDetector(
                    onTap: () {
                      CreditDialog(
                        context: context,
                        widget: MonthlyCreditItemListAlert(
                          date: DateTime.parse('$homeListSelectedYearmonth-01 00:00:00'),
                          isar: widget.isar,
                          item: element.name,
                          creditDetailList: creditDetailList ?? <CreditDetail>[],
                        ),
                      );
                    },
                    child: Container(
                      width: context.screenSize.width / 6,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: Color(lineColor!.toInt()).withOpacity(0.2), borderRadius: BorderRadius.circular(10)),
                      child: FittedBox(
                          child: Text(element.name,
                              style: const TextStyle(fontSize: 10), maxLines: 3, overflow: TextOverflow.ellipsis)),
                    ),
                  ),
                  Text(sum.toString().toCurrency()),
                ],
              ),
            ));
          }
        }
      });

      list
        ..add(const SizedBox(height: 30))
        ..add(Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Container(),
            IconButton(
              onPressed: () {
                CreditDialog(
                  context: context,
                  widget: CategoriesPriceTabAlert(
                    isar: widget.isar,
                    date: DateTime.parse('$homeListSelectedYearmonth-01 00:00:00'),
                    configList: configList,
                    creditItemList: creditItemList,
                    creditDetailList: creditDetailList,
                    index: (selectedYearmonthList..sort((String a, String b) => -1 * a.compareTo(b)))
                        .indexWhere((String element) => element == homeListSelectedYearmonth),
                  ),
                );
              },
              icon: Icon(Icons.pages_rounded, color: Colors.greenAccent.withOpacity(0.4)),
            ),
          ],
        ))
        ..add(Column(children: list2));
    }

    list.add(const SizedBox(height: 50));

    return CustomScrollView(
      slivers: <Widget>[
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (BuildContext context, int index) =>
                DefaultTextStyle(style: const TextStyle(fontFamily: 'KiwiMaru', fontSize: 12), child: list[index]),
            childCount: list.length,
          ),
        ),
      ],
    );
  }

  ///
  Widget _displayYearmonthList() {
    selectedYearmonthList = <String>[];

    final List<Widget> list = <Widget>[];

    final String homeListSelectedYearmonth =
        ref.watch(appParamProvider.select((AppParamsResponseState value) => value.homeListSelectedYearmonth));

    if (settingConfigMap['start_yearmonth'] != null && settingConfigMap['start_yearmonth'] != '') {
      final List<String> exYearmonth = settingConfigMap['start_yearmonth']!.split('-');

      if (exYearmonth.length > 1) {
        if (exYearmonth[0] != '' && exYearmonth[1] != '') {
          final DateTime firstDate = DateTime(exYearmonth[0].toInt(), exYearmonth[1].toInt());

          /// 開始年月〜翌月末まで（以前は1日ずつループしていたのを1ヶ月ずつに変更。表示される年月は同じ）
          final DateTime now = DateTime.now();

          final DateTime lastDate = DateTime(now.year, now.month + 2, 0);

          /// 目印を付け終わった年
          final Set<int> yearFirstRowKeyAddedSet = <int>{};

          for (DateTime month = DateTime(firstDate.year, firstDate.month);
              !month.isAfter(lastDate);
              month = DateTime(month.year, month.month + 1)) {
            final String yearmonth = month.yyyymm;

            //===============================
            final List<Credit> creList = List<Credit>.of(_creditListByYearmonth[yearmonth] ?? <Credit>[]);
            int sum = 0;
            for (final Credit element in creList) {
              sum += element.price;
            }
            //===============================

            //===============================
            final List<CreditDetail> itemBlankCreditDetailList =
                List<CreditDetail>.of(_blankCreditDetailListByYearmonth[yearmonth] ?? <CreditDetail>[]);
            //===============================

            /// その年の最初の行に目印を付ける（年ボタンでここまでスクロールする）
            GlobalKey? yearFirstRowKey;
            if (!yearFirstRowKeyAddedSet.contains(month.year)) {
              yearFirstRowKeyAddedSet.add(month.year);
              yearFirstRowKey = _yearFirstRowKeyMap.putIfAbsent(month.year, () => GlobalKey());
            }

            list.add(Container(
              key: yearFirstRowKey,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.3)))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  /////////////

                  SizedBox(
                    width: 80,
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                                decoration: BoxDecoration(
                                    color: (yearmonth == homeListSelectedYearmonth)
                                        ? Colors.yellowAccent.withOpacity(0.3)
                                        : Colors.transparent),
                                child: Text(yearmonth),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                alignment: Alignment.topRight,
                                child: GestureDetector(
                                  onTap: () {
                                    ref.read(appParamProvider.notifier).setInputButtonClicked(flag: false);

                                    CreditDialog(
                                      context: context,
                                      widget: CreditInputAlert(
                                        isar: widget.isar,
                                        date: DateTime.parse('$yearmonth-01 00:00:00'),
                                        creditList: creList,
                                        creditBlankCreditDetailList: itemBlankCreditDetailList,
                                      ),
                                    );
                                  },
                                  child: Icon(Icons.input, color: Colors.greenAccent.withOpacity(0.4)),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Container(
                                alignment: Alignment.topRight,
                                child: GestureDetector(
                                  onTap: () {
                                    ref
                                        .read(appParamProvider.notifier)
                                        .setHomeListSelectedYearmonth(yearmonth: yearmonth);

                                    _scaffoldKey.currentState!.openEndDrawer();
                                  },
                                  child: Icon(Icons.list, color: Colors.greenAccent.withOpacity(0.4)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),
                      ],
                    ),
                  ),

                  /////////////

                  Expanded(
                    child: Container(
                      height: context.screenSize.height / 10,
                      decoration: BoxDecoration(border: Border.all(color: Colors.white.withOpacity(0.2))),
                      child: Scrollbar(
                        thumbVisibility: true,
                        controller: _getScrollController(yearmonth),
                        child: ListView.separated(
                          controller: _getScrollController(yearmonth),
                          itemBuilder: (BuildContext context, int index) {
                            //-----------------------------
                            /// 索引から取得（creditDetailDate順にソート済み）
                            final List<CreditDetail> creDetList = List<CreditDetail>.of(
                                _creditDetailListByCreditKey['${creList[index].date}|${creList[index].price}'] ??
                                    <CreditDetail>[]);
                            //-----------------------------

                            ////////////////////////// 同数チェック
                            int inputedCreditDetailDateCount = 0;
                            int inputedCreditDetailItemCount = 0;
                            int inputedCreditDetailPriceCount = 0;
                            int inputedCreditDetailDescriptionCount = 0;
                            ////////////////////////// 同数チェック

                            int sum = 0;
                            for (final CreditDetail element in creDetList) {
                              sum += element.creditDetailPrice;

                              ////////////////////////// 同数チェック
                              if (element.creditDetailDate != '') {
                                inputedCreditDetailDateCount++;
                              }
                              if (element.creditDetailItem != '') {
                                inputedCreditDetailItemCount++;
                              }
                              if (element.creditDetailPrice != 0) {
                                inputedCreditDetailPriceCount++;
                              }
                              if (element.creditDetailDescription != '') {
                                inputedCreditDetailDescriptionCount++;
                              }
                              ////////////////////////// 同数チェック
                            }

                            ////////////////////////// 同数チェック
                            final Map<int, String> countCheck = <int, String>{};
                            countCheck[inputedCreditDetailDateCount] = '';
                            countCheck[inputedCreditDetailItemCount] = '';
                            countCheck[inputedCreditDetailPriceCount] = '';
                            countCheck[inputedCreditDetailDescriptionCount] = '';
                            final bool sameNumFlag;
                            if (countCheck.length > 1) {
                              sameNumFlag = false;
                            } else {
                              sameNumFlag = true;
                            }

                            ////////////////////////// 同数チェック

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                  border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.3)))),
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: (creList[index].price == sum)
                                          ? sameNumFlag
                                              ? Colors.greenAccent.withOpacity(0.3)
                                              : Colors.yellowAccent.withOpacity(0.3)
                                          : Colors.black.withOpacity(0.3),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),

                                  //------------------
                                  const SizedBox(width: 10),

                                  //------------------

                                  SizedBox(
                                    width: 30,
                                    child: Text(
                                      DateTime.parse('${creList[index].date} 00:00:00').day.toString().padLeft(2, '0'),
                                    ),
                                  ),

                                  //------------------
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          creList[index].name,
                                          style: const TextStyle(color: Colors.grey),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Container(
                                          alignment: Alignment.topRight,
                                          child: Text(creList[index].price.toString().toCurrency()),
                                        ),
                                      ],
                                    ),
                                  ),

                                  //------------------

                                  const SizedBox(width: 10),

                                  //------------------
                                  GestureDetector(
                                    onTap: () {
                                      ref.read(appParamProvider.notifier).setInputButtonClicked(flag: false);

                                      CreditDialog(
                                        context: context,
                                        widget: CreditDetailInputAlert(
                                          isar: widget.isar,
                                          creditDate: DateTime.parse('${creList[index].date} 00:00:00'),
                                          creditPrice: creList[index].price,
                                          creditItemList: creditItemList ?? <CreditItem>[],
                                          creditDetailList: creDetList,
                                        ),
                                      );
                                    },
                                    child: Icon(Icons.input, size: 20, color: Colors.greenAccent.withOpacity(0.4)),
                                  ),

                                  //------------------

                                  const SizedBox(width: 10),
                                ],
                              ),
                            );
                          },
                          separatorBuilder: (BuildContext context, int index) => Container(),
                          itemCount: creList.length,
                        ),
                      ),
                    ),
                  ),

                  /////////////

                  Container(width: 60, alignment: Alignment.topRight, child: Text(sum.toString().toCurrency())),

                  /////////////
                ],
              ),
            ));

            if (creList.isNotEmpty) {
              selectedYearmonthList.add(yearmonth);
            }
          }
        }
      }
    }

    return CustomScrollView(
      controller: _yearmonthListScrollController,
      slivers: <Widget>[
        /// 年ボタンで画面外の年までスクロールできるよう、行を最初から全部作っておく
        /// （SliverList は見えている行しか作らないため、画面外の年の目印が見つからない）
        // SliverList(
        //   delegate: SliverChildBuilderDelegate(
        //     (BuildContext context, int index) =>
        //         DefaultTextStyle(style: const TextStyle(fontFamily: 'KiwiMaru', fontSize: 12), child: list[index]),
        //     childCount: list.length,
        //   ),
        // ),
        SliverToBoxAdapter(
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'KiwiMaru', fontSize: 12),
            child: Column(children: list),
          ),
        ),
      ],
    );
  }

  ///
  Widget _displayYearButtonList() {
    final List<int> yearList = <int>[];

    if (settingConfigMap['start_yearmonth'] != null && settingConfigMap['start_yearmonth'] != '') {
      final List<String> exYearmonth = settingConfigMap['start_yearmonth']!.split('-');

      if (exYearmonth.length > 1 && exYearmonth[0] != '') {
        /// 年月一覧と同じく、開始年〜翌月末の年まで
        final DateTime now = DateTime.now();

        final int lastYear = DateTime(now.year, now.month + 2, 0).year;

        for (int year = exYearmonth[0].toInt(); year <= lastYear; year++) {
          yearList.add(year);
        }
      }
    }

    /// 年が増えたら横にスクロールする（左端から並べる）
    return Container(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
        child: Row(
          children: <Widget>[
            for (final int year in yearList)
              _YearButton(label: year.toString(), selected: _selectedYear == year, onTap: () => _onTapYear(year)),
          ],
        ),
      ),
    );
  }

  /// 年ボタン押下：その年の最初の行までスクロールする
  /// 同じ年をもう一度押したら、選択を外して画面最上部へスクロールする
  void _onTapYear(int year) {
    if (_selectedYear == year) {
      setState(() => _selectedYear = null);

      if (_yearmonthListScrollController.hasClients) {
        _yearmonthListScrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }

      return;
    }

    setState(() => _selectedYear = year);

    final BuildContext? rowContext = _yearFirstRowKeyMap[year]?.currentContext;

    if (rowContext != null) {
      Scrollable.ensureVisible(
        rowContext,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }
}

/// 年ボタン（押している間は少し縮んで色が変わり、選ばれている間は色が付く）
/// app_invest_cost_history_link の FilterButton と同じ作り
class _YearButton extends StatefulWidget {
  const _YearButton({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_YearButton> createState() => _YearButtonState();
}

class _YearButtonState extends State<_YearButton> {
  bool pressed = false;

  ///
  @override
  Widget build(BuildContext context) {
    Color bgColor = Colors.transparent;
    if (pressed) {
      bgColor = Colors.white.withOpacity(0.2);
    }
    if (widget.selected) {
      bgColor = Colors.yellowAccent.withOpacity(0.3);
    }

    return GestureDetector(
      onTapDown: (_) => setState(() => pressed = true),
      onTapUp: (_) => setState(() => pressed = false),
      onTapCancel: () => setState(() => pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: pressed ? 0.9 : 1,
        duration: const Duration(milliseconds: 80),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          width: 64,
          height: 28,
          // 押し間違えないように、ボタンどうしの間をあける
          margin: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bgColor,
            border: Border.all(color: Colors.white.withOpacity(0.5)),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(widget.label, style: const TextStyle(fontSize: 12, color: Colors.white)),
        ),
      ),
    );
  }
}
