# SolidWorks 2026 API — справочник для чертежа

Исторические живые пробы выполнены 28.11.2026 на корпусе и простых тестовых деталях. Это не проверка всех типов изделий.

Рабочий пример корпуса (`sw_build_{1_views,2_dims,3_title}.ps1`) в комплект не входит: он содержит конкретные координаты корпуса и не является универсальным шаблоном.

В версии навыка 2.0 добавлены аудит и параметризованный старт чертежа; исправлены помощники. Их компиляция проверяется отдельно от выполнения на модели. Перед новой API-веткой сверяй сигнатуру со справкой установленного SW.

## Запуск
- Справка: `C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\sldworksapi.chm`, `swconst.chm`. Распаковка — 7-Zip (`hh -decompile` не работает).
  Страница метода: `SolidWorks.Interop.sldworks~SolidWorks.Interop.sldworks.<IFace>~<Method>.html`, примеры `*_Example_CSharp.htm`.
- Сборки: `C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist\SolidWorks.Interop.{sldworks,swconst}.dll`.
- Подключение к запущенному SW: `(ISldWorks)Marshal.GetActiveObject("SldWorks.Application")`.
- Скрипт: PowerShell + `Add-Type` с C#. Файл .ps1 — UTF-8 с BOM. Запуск:
  `powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & .\x.ps1"`.
- Отладка: static `StringBuilder` и его вывод в `catch`; ошибки компиляции — `$Error | % { $_.TargetObject.Line }`.
- Пути в C# — `System.IO.Path.Combine` (Bash-heredoc съедает `\\`).

## Проверено на живом SW
| Задача | Вызов |
|---|---|
| Открыть STEP | `sw.GetImportFileData(path)` → `sw.LoadFile4(path, "r", imp, ref err)` |
| Выгрузить STEP копией | `sw.SetUserPreferenceIntegerValue((int)swUserPreferenceIntegerValue_e.swStepAP, 214)` → `doc.Extension.SaveAs3("x.step", 0, 1 \| 2 /*Silent\|Copy*/, null, null, ref e, ref w)`; исходник не меняется. Пример с обратным импортом — `scripts/sw_export_step.ps1` (04.12.2026) |
| Сохранить SLDPRT / PDF | `doc.Extension.SaveAs3(name, 0, 1 /*Silent*/, data, null, ref e, ref w)`; для PDF `data = (IExportPdfData)sw.GetExportFileData(1)` |
| Новый чертёж | `sw.NewDocument(@"C:\ProgramData\SOLIDWORKS\SOLIDWORKS 2026\templates\gost-part drw.drwdot", 8 /*A3*/, 0.42, 0.297)` — стандарт уже GOST (6), первый угол, 1:1, но формат пустой |
| Рамка и основная надпись ГОСТ | `dd.SetupSheet6("Лист1", 8, 12 /*Custom*/, 1, 1, true, @"...\lang\english\sheetformat\a3 - gost_sh1_land.slddrt", 0.42, 0.297, "", false, 0,0,0,0, 1,1)` |
| Вид из модели | `dd.CreateDrawViewFromModelView3(fullPath, viewName, x, y, 0)`; имена видов **локализованы** (`*Спереди`, `*Сверху`, `*Изометрия`…) — брать из `part.GetModelViewNames()` |
| Линия разреза | `dd.ActivateView(v.GetName2())` → `ClearSelection2(true)` → `SketchManager.CreateLine(...)` (координаты в системе вида) → `seg.Select4(false, null)` |
| Разрез | `dd.CreateSectionViewAt5(x, y, 0, "А", 0, null, 0)` → вид «Разрез А-А»; кириллица в метке работает; сменить — `IDrSection.SetLabel2` |
| Осевая на виде | `SelectByID2(v.GetName2(), "DRAWINGVIEW", 0,0,0, false, 0, null, 0)` → `dd.InsertCenterLine2()`; на виде с торца осевые и метки центра ставятся сами |
| Линия сечения по ГОСТ (разомкнутая, без соединения) | `Extension.SetUserPreferenceInteger(542, 0, 2)` → True, видно на PDF |
| Геометрия вида | `v.GetOutline()` = [xmin ymin xmax ymax] м (+~6 мм поля); `v.Position` — центр; `v.ModelToViewTransform.ArrayData` — 9 rot, 3 trans, scale |
| Масштаб листа | `ISheet.SetScale(2, 1, true, false)`, затем `v.UseSheetScale = 1` (масштаб из SetupSheet6 не применяется) |
| Точка модели → лист | `mu.CreatePoint(m/1000).MultiplyTransform(v.ModelToViewTransform).ArrayData` |
| Размер | Выбор ребра через `IView.SelectEntity` после геометрического поиска, см. `Sel()` ниже → `AddDimension2`, `AddDiameterDimension2`, `AddRadialDimension2`; `GetSystemValue2("")` возвращает м для линейных размеров и радианы для угловых |
| Префикс размера | `IDisplayDimension.SetText(1, "3 отв. <MOD-DIAM>")` — заменяет префикс целиком |
| Центровая метка | выбрать окружность → `dd.InsertCenterMark3(2 /*Single*/, false, false)` |
| Подпись «А-А» без «СЕЧЕНИЕ» | toggle `(242, 0, false)` + integer `(245, 302, 0)` |
| Подпись вида — сдвинуть | `v.GetNotes()` → `INote.GetAnnotation()` → `IAnnotation.SetPosition2(x, y, 0)` |
| Без незначащих нулей | integer `(15, 0, 2)` |
| PDF чёрно-белый | `sw.SetUserPreferenceToggle(323, false)` |
| Основная надпись | `dm.Extension.get_CustomPropertyManager("").Add3("Наименование", 30, "Корпус", 2)` на чертеже → 0, поле `$PRP:"Наименование"` заполнилось |
| Найти/закрыть документ | `sw.GetOpenDocumentByName(path)`, `sw.CloseDoc(title)` |

## Грабли
- Разрез выровнен с видом-родителем: его `Position` по y игнорируется.
- Точку выбора ребра ставить подальше от соседних рёбер: иначе ловится не то ребро (размер стал угловым).
- Авто-метки центра (toggle 189) ставятся на каждое скругление — выключать.
- Предупреждения C# в Add-Type — ошибки: неиспользуемое поле ломает компиляцию.
- Начало модели ≠ центр вида: у `*Спереди` в (0.310, 0.170) начало модели на листе 0.316. Линия `x = 0` в эскизе вида легла на 6 мм мимо оси.
  Проверено: ось в эскизе вида — `x = trans[0] − Position[0]`.
- Пробы создавали несохранённые документы. Переиспользовать/закрывать можно только свои известные результаты; несохранённые изменения пользователя не терять. Повторное нанесение размеров без очистки создаёт дубли.
- На A2 `SelectByID2(..., "EDGE", x, y)` выбирает вид (тип 12), а не ребро. Надёжно так: `v.GetVisibleEntities2(null, 1)` → каждое ребро разбить `ICurve.GetTessPts` → перевести точки через `ModelToViewTransform` → взять ближайшее к точке модели → `v.SelectEntity(edge, append)`. Вершина: `IEdge.GetStartVertex/GetEndVertex`. Это `Sel()` в `sw_build_2_dims.ps1`; разбиение вида на 140 рёбер занимает около 30 с.
- Размер на эскизе вида (окружность центров) открывает окно «Изменить», и скрипт ждёт. Перед ним выключать toggle 10 (`swInputDimValOnCreate`), после — вернуть.
- Эскиз вида на листе 2:1: координата = (лист − `Position`) / 2.
- Угловой размер: текст снаружи угла даёт дополнение (150° вместо 30°). Ставить текст внутри угла.
- Размер от осевой (`InsertCenterLine2`) до ребра SW мерит от **конца** осевой при любом порядке выбора (5,17 / 17,8 вместо 4). Положение оси давать размером от стенки или торца.
- Размер на одном прямом ребре (`AddDimension2`) — длина ребра.
- Окно «Изменить» уже висит: UIAutomation — окно с именем «Изменить» процесса SLDWORKS → `PostMessage(hwnd, 0x0111, 1, 0)` (WM_COMMAND, IDOK). SetFocus + SendKeys не сработали.
- Касательные рёбра (линии перехода): `v.SetDisplayTangentEdges2(0)` у каждого вида.
- Осевая эскиза: `ISketchSegment.Style = 4`.
- Наложение текстов размеров в выводе скрипта не видно — только по картинке PDF (модуль `pymupdf`, не `fitz`).
- Б-Б только сечение, без выравнивания, в обратную сторону: `CreateSectionViewAt5(x, y, 0, "Б", 37, null, 0)`. Выносной: окружность в эскизе вида → `CreateDetailViewAt4(x, y, 0, 0, 5, 1, "В", 1, true, false, false, 5)`. Тип вида: 2 — разрез, 3 — выносной; метка — `((IDrSection)v.GetSection()).GetLabel()`.
- Сдвиг вида так, чтобы точка модели легла в точку листа: `Place()` в `sw_build_1_views.ps1` (работает и для невыровненных видов).
- Фаска: `dd.AddChamferDim(x, y, 0)` после выбора ребра фаски и соседнего; значения — `GetSystemChamferValues(ref L, ref A)`.

## Обозначения, виды, листы, сборка — проверено пробами 28.11.2026
Пробы шли телами для `scripts/sw_template.ps1` на копиях; результаты смотрены на PDF.

**Допуски и посадки** (`var tol = (IDimensionTolerance)dim.Tolerance;`, сначала `Type`, потом значения):
- посадка: `tol.Type = 7; tol.SetFitValues("", "h7")` (вал) / `("H8", "")` (отверстие) → «Ø47 h7»; посадка с отклонениями — `Type = 8`;
- отклонения: `tol.Type = 2; tol.SetValues(-0.0003, 0)` (м) → True; симметричный — `Type = 4; SetValues(-0.0002, 0.0002)`;
- **`SetValues2(...)` возвращает False при любом WhichConfigurations (2, 1, 0, −1)** — не использовать.

**Шероховатость:** выбрать ребро (`Sel`) → `dm.Extension.InsertSurfaceFinishSymbol3(1, 1 /*выноска прямая; 0 — без*/, x, y, 0, 0, 7, "", "", "", "", "Ra 1,6", "", "")` → `ISFSymbol`, привязан к ребру. По умолчанию вид ISO; ГОСТ-вид — `sf.GOSTNotation = true`. Проверено по PDF (03.12.2026): в ГОСТ-виде над полкой выводится только `sf.SetText(2, "Ra 3,2")`; текст из аргумента вызова (слот 5) не виден. Без выбранной кромки знак встаёт в (0, 0) листа — двигать `((IAnnotation)sf.GetAnnotation()).SetPosition2(x, y, 0)` (точка — нижняя вершина). Точку символа выбирать в стороне от размеров — налезает. `AddChamferDim(x, y)` тоже ставит текст не в (x, y) — после создания `SetPosition2`.

**База:** `Sel(ребро)` → `(IDatumTag)dm.InsertDatumTag2()` → `SetLabel("Г")` → `((IAnnotation)dt.GetAnnotation()).SetPosition2(x, y, 0)`.

**Допуск формы/расположения:** `Sel(ребро)` → `(IGtol)dm.InsertGtol()` → `SetFrameSymbols2(1, "<IGTOL-PERP>", false, "", false, "", "", "", "")` → `SetFrameValues2(1, "0,02", "", "Г", "", "")` → рамка «⊥ | 0,02 | Г» с выноской. Имена символов (`<IGTOL-XXX>`): ANGULAR, CIRC, CONC, CYL, FLAT, LPROF, PARA, PERP, POSI, SPROF, SRUN, STRAIGHT, SYMMETRY, TRUN — из `lang\english\gtol.sym`.

**Новая деталь кодом:** `sw.NewDocument(templates\gost-part.prtdot, 0,0,0)`; плоскости по-русски («Спереди») — брать первый `RefPlane` перебором `FirstFeature/GetNextFeature`; `SketchManager.InsertSketch(true)`, `CreateCircleByRadius(0,0,0,r)`, `FeatureManager.FeatureExtrusion3(true,false,false,0,0,L, 0,false,false,false,false,0,0,false,false,false,false,true,true,true,0,0,false)`.
**Имена видов модели — русские:** `*Спереди, *Сверху, *Слева, *Справа, *Снизу, *Сзади, *Изометрия, *Триметрия, *Диметрия` (`pm.GetModelViewNames()`); `"*Top"` → null.

**Косметическая резьба:** в детали выбрать круговую кромку (`SelectByID2("", "EDGE", x,y,z, ...)`) → `FeatureManager.InsertCosmeticThread3(8, "Machine Threads", "M20x2.5", 0.0175 /*малый Ø*/, 0 /*глухая*/, 0.03, "М20")` → фича есть, на виде тонкие линии резьбы, `IView.GetCThreads()` = 1. Но стандарт не применился (`Standard = -2`, `Size` пусто) — обозначение «М20» ставить заметкой. `InsertModelAnnotations3(0, 1 /*CThreads*/, ...)` вернул null.

**Виды:**
- проекционный: выбрать вид (`SelectByID2(имя, "DRAWINGVIEW", 0,0,0, ...)`) → `dd.CreateUnfoldedViewAt3(x, y, 0, false)`;
- невидимые линии: `v.SetDisplayMode4(false, 2 /*HIDDEN*/, false, true, false)` → True, `GetDisplayMode2() = 2` (на цилиндре невидимых нет — на PDF не проверено);
- по стрелке: `Sel(ребро)` → `dd.CreateAuxiliaryViewAt2(x, y, 0, false, "В", true, false)` → вид типа 5 со стрелкой и буквой;
- повёрнутый: `v.Angle = Math.PI / 6` (рад) — работает; значок «повёрнуто» ЕСКД не проверен;
- разрыв: `v.InsertBreak3(1 /*линии горизонтальные*/, p1, p2, 1, 1, false)` — **p1, p2 относительно центра вида** (`лист − v.Position`), в листовых координатах лист вернул null; затем выбрать вид и `dd.BreakView()` → `IsBroken() = True`.

**Авторазмеры:** выбрать вид → `dd.AutoDimension(1 /*All*/, 1, 1, 1, 1)` → 1; цилиндр: 60 и Ø20, круг: Ø20. Расстановка грубая — годится как черновик.

**Второй лист:** `dd.NewSheet4("Лист2", 8, 12, 1, 1, true, sheetformat\a3 - gost_sh2_land.slddrt, 0.42, 0.297, "", 0,0,0,0, 1,1)` → True, лист с основной надписью последующих листов; в первом «Листов 2» обновилось само.

**Сборка:** `NewDocument(templates\gost-assy.asmdot)` → `((IAssemblyDoc)am).AddComponent5(путь_детали_открытой, 0, "", false, "", x, y, z)` → Component2 (первый — зафиксирован). Чертёж: `gost-assly drw.drwdot` (в основной надписи «СБ»), вид `*Изометрия` сборки.
- Спецификация: `vi.InsertBomTable4(false, x, y, 1 /*X,Y — левый верхний угол*/, 2 /*TopLevel; 1 PartsOnly*/, vi.ReferencedConfiguration, lang\russian\bom-standard.sldbomtbt, false, 0, false)` → «ПОЗИЦИЯ | ОБОЗНАЧЕНИЕ | ОПИСАНИЕ | К-ВО», строка «1 | Вал | | 2». **Конфигурацию передавать явно** (`""` → таблица из одной шапки); при `UseAnchorPoint = true` X, Y игнорируются. Ширина таблицы ~0,2 м — ставить X так, чтобы не вылезла за рамку.
- Позиции: выбрать вид → `var ab = dd.CreateAutoBalloonOptions(); ab.Layout = 1; ab.IgnoreMultiple = true; ab.Style = 1; ab.UpperTextContent = 1; dd.AutoBalloon5(ab)` → позиция «1» с выноской. Если на листе есть пустая спецификация, позиции получают «*» — сначала удалить её.
- Удалить спецификацию: перебор `dm.FirstFeature()`, тип `"BomFeat"` → `((IBomFeature)f.GetSpecificFeature2()).GetTableAnnotations()` для проверки → `f.Select2(false, 0); dm.Extension.DeleteSelection2(0)`. Удалить позиции: `vi.GetFirstNote()/GetNext()`, `n.IsBomBalloon()` → `Select3(true, null)` → `DeleteSelection2(0)`.
- Спецификации ЕСКД (форма 1, отдельный документ) в стандартных шаблонах нет — это таблица на поле чертежа.
- После пробы закрывать только созданные этой пробой документы по известным именам, проверив сохранение. `CloseAllDocuments` не применять для очистки: он затрагивает документы пользователя.

**Не проверено живым SW:** листовой металл и развёртка (`CreateFlatPatternViewFromModelView3`), сварка (`InsertWeldSymbol3`). **Не проверено:** `AddHoleCallout2` (нужно отверстие мастера), ручная позиция `InsertBOMBalloon2` (у неё не 6 аргументов — смотреть сигнатуру рефлексией).

## Из справки, не проверено
- Размеры: выбрать кромки (`IView.SelectEntity`, `GetVisibleEntities2(comp, 1 /*Edge*/)`; `SelectByID2` по листу ненадёжен) → `IModelDoc2.AddDimension2(x,y,z)`, `AddDiameterDimension2`, `Extension.AddDimension(x,y,z, dir 0..3)`.
  Знак Ø: `IDisplayDimension.SetText(1 /*Prefix*/, "<MOD-DIAM>")`.
- Размеры из модели: `dd.InsertModelAnnotations3(0, 8 /*Dimensions*/, true, true, false, false)` — у STEP-тела размеров нет, поэтому бесполезно.
- Прочее: `IModelDoc2.InsertNote`, `ISheet.SetTemplateName` + `ReloadTemplate`.

## Константы
- `swUserPreferenceIntegerValue_e`: DimensionStandard 13 (GOST = 6); SectionViewLabels Name 245, Label 246, Scale 247, Delimiter 248; SectionViewLineStyleDisplay 542 (0 — стандарт с соединением, 1 — альтернатива без, 2 — стандарт без).
- `swUserPreferenceToggle_e`: AutoInsertCenterMarks 189, AutoInsertCenterLines 190, SectionViewLabels_PerStandard 242, _Stacked 243, _AboveView 338, SectionHideShoulders 494.
- `swUserPreferenceStringValue_e`: SectionViewLabels_CustomName 83. `swUserPreferenceOption_e`: swDetailingSectionView 302.
- `swSelectType_e`: DRAWINGVIEWS 12, DIMENSIONS 14, SECTIONLINES 16. `swViewEntityType_e`: Edge 1, Vertex 2, Face 3, Silhouette 4.
- `swDwgTemplates_e`: Custom 12, None 13. `swDwgPaperSizes_e`: A3 8. `swDisplayMode_e`: HIDDEN 2.
- `swInputDimValOnCreate` toggle 10; PDF цветной toggle 323; без незначащих нулей integer 15 = 2.
- `swCustomInfoType_e`: Text 30. `swCustomPropertyAddOption_e`: DeleteAndAdd 2. `swDrawingViewTypes_e`: разрез 2, выносной 3. `swDwgPaperSizes_e`: A2 9.
- Скрипты-пробы (в комплект не входят): `sw_open_step.ps1`, `sw_drawing_probe.ps1` (чертёж, вид, разрез), `sw_drawing_probe2.ps1` (рамка, осевая, трансформация).

## Универсальные помощники версии 2.0

Сигнатуры и структуры ниже сверены с установленным interop и локальной справкой SW 2026; это не замена живой проверке конкретного чертежа.

- `IPartDoc.GetBodies2(0/1,false)` — твёрдые/поверхностные тела, включая скрытые. `IBody2.GetBodyBox()` — **приблизительный** параллелепипед; справка запрещает использовать его для точных сравнений и расчётов. Для числа размера измерять геометрию отдельно.
- `IFace2.GetArea()` — м²; `GetSurface()` → `ISurface.IsPlane/IsCylinder/IsCone/IsSphere/IsTorus`.
- `PlaneParams`: normal XYZ, rootPoint XYZ (последние в м). Нормаль поверхности не обязательно совпадает с внешней нормалью грани тела.
- `CylinderParams`: origin XYZ (м), axis XYZ, radius (м). Это аналитическая поверхность, не подтверждение отверстия/резьбы.
- `IView.GetDetail()` → `IDetailCircle.GetLabel()`: точный выбор выносного вида по букве. При неоднозначности используй имя вида на текущем листе.
- `IExportPdfData.SetSheets(1,null)`: 1 = `swExportData_ExportAllSheets`. В SW 2026 возвращает False, а PDF пишется (03.12.2026, однолистовой чертёж) — bool только в лог; проверять файл и число страниц PDF. Многолистовой экспорт после этого не проверен.
- Тип размера — `IDisplayDimension.Type2` (`swDimensionType_e`): 2 линейный, 3 угловой, 5 радиальный, 6 диаметр, 10 фаска, 11/12 горизонтальный/вертикальный линейный, 16 угловой ординатный. `IDimension.GetType()` в SW 2026 возвращает 0 у всех размеров (03.12.2026: диаметр дал Type2 = 6 и GetType = 0) — не использовать.
- Префикс `SetText(1, "8 отв. ")` заменяет Ø у диаметра — писать `"8 отв. <MOD-DIAM>"`.
- `sw_views.ps1` получает пути шаблона/формата, точное имя вида, конфигурацию, формат и масштаб параметрами. Настройки GOST и первый угол — стартовый профиль, который следует проверить по заданию и PDF.
- `sw_template.ps1`: `RequireView` для точного имени; `Expect` для численного контроля; `ExpectType` для вида размера; `Invalidate` после изменения геометрии. Не рассчитывай на идемпотентность нанесения аннотаций.
- `Label` допускает единственную заметку вида; при нескольких выбирай нужный `INote` и `MoveNote`, чтобы не сдвинуть все ТТ.
- `probe_edges.ps1`: `PV_N` — точное имя вида, имеет приоритет над `PV_T/PV_L`. Только текущий лист; неоднозначный выбор прекращает работу. Сборки требуют отдельного обхода компонентов.
- `SketchCircleDia` использует проверенную для примера систему эскиза вида и переданный масштаб. Для видов с собственным масштабом/поворотом сначала проверь преобразование на пробной геометрии; не применяй вслепую коэффициент листа.

Локальные страницы справки: `ISurface~CylinderParams.html`, `ISurface~PlaneParams.html`, `IBody2~GetBodyBox.html`, `IView~GetDetail.html`, `IExportPdfData~SetSheets.html` с префиксом `SolidWorks.Interop.sldworks~SolidWorks.Interop.sldworks.`.

## Второй цикл: корпус подшипника из NX (03.12.2026)
Скрипты примера (`bh_{1_views,2_dims,2b_fix30,3_title}.ps1`, `nx_export_step.py` — STEP из .prt через NXOpen `DexManager.CreateStepCreator`) в комплект не входят. Тело вращения с фланцем: вид с торца + разрез А-А, выносные Б Д Г К 5:1, A2 2:1, ~60 размеров, база, биение, цилиндричность, Ra, ТТ. Цикл подошёл и для второго типа детали.
- **Направление разреза = направление линии в эскизе родителя** (от первой точки ко второй); `CreateSectionViewAt5(..., 0, null, 0)` без флага обращения.
- **Подпись выносного «Б (5:1)»:** toggle 240, 241 = false; integer 241/243/244 с опцией 301 (имя, масштаб, разделитель) — значения в `bh_1_views.ps1`, проверено по PDF.
- **Скрыть начала, оси, плоскости, СК, эскизы на видах:** `x.SetUserPreferenceToggle(t, 0, false)` для t = 4, 5, 6, 13, 195, 196, 219.
- **Перед `GetVisibleEntities2`** после активации чертежа — `dm.ForceRebuild3(false)`, иначе видимые рёбра неполные (гипотеза о причине; с вызовом выбор рёбер стабилен).
- **Линия в эскизе вида** (`SkLine`): координаты делить на `v.ScaleDecimal`, а не на масштаб листа — у выносных свой масштаб.
- **База только на ребро:** `Sel(ребро)` → `InsertDatumTag2` → видима. Привязка к размеру (`Annotation.Select3` размера) создаёт **невидимую** базу — не использовать.
- **Угловой размер: четверть угла задаёт пара рёбер, а не точка текста.** Пара (конус, линия R25) давала 150° при любой точке текста; пара (линия R27, конус) с текстом внутри угла — 30°. При 150° пробовать другую пару/порядок, проверять `GetSystemValue2` и удалять неверный.
- **Первый прогон 2_dims — «мягкий»:** каждый размер в `try/catch` с `FAIL тег`, в конце «dimension fails N». Видны все ошибки за один прогон вместо остановки на первой.
- **Исправление без полной пересборки:** удалить неверный размер (`((IAnnotation)d.GetAnnotation()).Select3(false,null); dm.EditDelete()`) и добавить новый отдельным скриптом-патчем (класс с другим именем). Сдвиг текстов — `sw_patch -Move`.
- **Нулевое отклонение** `Type = 2; SetValues(нижнее, верхнее)` (м) с нулём печатается «+0,25 / 0,00»; по ГОСТ ноль обычно без знаков — настройка, убирающая «0,00», не найдена (гипотеза: свойство стиля допуска).
- **Общий знак Ra** через `InsertSurfaceFinishSymbol3(1, ...)` выходит со знаком «со снятием материала» (с полкой); знак без указания способа — тип символа не проверен.
- **Дорисовка патчем** (`bh_2c_add.ps1`, `bh_2d_run50.ps1`): `scripts/patch_gen.py src_2_dims.ps1 dst.ps1 body.txt --class SWx [--axis-vtx]` — копия скрипта размеров с новым классом, открытием чертежа при необходимости и своим телом Run; проверка `-CompileOnly`. Запускать один раз.
- **Размер от оси детали до точки на разрезе** (`--axis-vtx` → `AxisVtx`): линия эскиза на оси вида (`SkLine`) + `Sel(v,"VERTEX",точка)` → `AddDimension2` даёт перпендикулярное расстояние (проверено: 18,50 и 12,07). `Sel` берёт **ближайшую реальную вершину** — край канала, не его ось: 12,07 вместо 12,5 исходника. До оси отверстия нужна точка эскиза на оси — не проверено.
- **Рамка допуска / знак Ra — только к существующему ребру в этой точке:** на Z, где у профиля нет ребра, `sel False` (Ø50h7 на Z30 вместо Z36). Точку выноски брать по профилю разреза из аудита, при сомнении — `probe_edges.ps1`.
- **После `SaveAs3` чертёж остаётся «изменённым»:** `sw_close` пишет `DIRTY, not closed` (дважды на этом цикле). Если в логе последнее `save True` после последней правки — закрывать `sw_close имя -Discard`. Причина флага — гипотеза (перестроение после сохранения).
