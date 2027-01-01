# Changelog

## [5.1.0](https://github.com/yschimke/rc-players/compare/v5.0.0...v5.1.0) (2027-01-01)


### Features

* a Flutter plugin that plays documents with the Compose player ([#1483](https://github.com/yschimke/rc-players/issues/1483)) ([a05f7dc](https://github.com/yschimke/rc-players/commit/a05f7dc9594fd81432924e8d1e2780b78aea1860))
* **edit:** unwrap boxes that add nothing to their one child ([#1488](https://github.com/yschimke/rc-players/issues/1488)) ([bd8d326](https://github.com/yschimke/rc-players/commit/bd8d32649d523537694811f0c7ab04632dc9c536))
* publish the structured and reactive data modules, with Android ([#1490](https://github.com/yschimke/rc-players/issues/1490)) ([6576aa2](https://github.com/yschimke/rc-players/commit/6576aa2a945ec9e15dc92eb2359f60da5d0df183))
* **rc-tools:** keep a document playing with rcrender -i ([#1481](https://github.com/yschimke/rc-players/issues/1481)) ([6ea020f](https://github.com/yschimke/rc-players/commit/6ea020ffa194ed4556f4dda33a5b42514262463d))
* **widget:** publish any document as a widget on older Android ([#1485](https://github.com/yschimke/rc-players/issues/1485)) ([0e1f6cc](https://github.com/yschimke/rc-players/commit/0e1f6cc8ccf50c88a907b88b65c6c8f8950384ca))


### Bug Fixes

* **edit:** don't bind a measurement of no component when unwrapping boxes ([#1489](https://github.com/yschimke/rc-players/issues/1489)) ([85e42cf](https://github.com/yschimke/rc-players/commit/85e42cff884c0212a14e81f4b41a9b0473467556))
* **edit:** draw dates, place overlaid controls and run one tap on Android 16's launcher ([#1482](https://github.com/yschimke/rc-players/issues/1482)) ([85a19e5](https://github.com/yschimke/rc-players/commit/85a19e547348d9de232616ac9cab3b935e5bf796))
* **edit:** keep the outer click on a picture that fills only its own padded part ([#1486](https://github.com/yschimke/rc-players/issues/1486)) ([3568e91](https://github.com/yschimke/rc-players/commit/3568e913ba39f3126a353908e6fabc79c0528429))
* **flutter:** compile the iOS plugin ([#1487](https://github.com/yschimke/rc-players/issues/1487)) ([6377eb3](https://github.com/yschimke/rc-players/commit/6377eb3deaf966a1d22881327019b680944b058d))

## [5.0.0](https://github.com/yschimke/rc-players/compare/v4.22.0...v5.0.0) (2027-01-01)


### ⚠ BREAKING CHANGES

* **creation:** embed the pictures of a live document session ([#1429](https://github.com/yschimke/rc-players/issues/1429))
* create and edit documents in native Linux code ([#1406](https://github.com/yschimke/rc-players/issues/1406))

### Features

* a document's own controls for live media ([#1455](https://github.com/yschimke/rc-players/issues/1455)) ([14f1649](https://github.com/yschimke/rc-players/commit/14f16497f1139ab6e9808c0250a511307b82f804))
* AndroidX OEM opcodes, and experimental structured data operations ([#1405](https://github.com/yschimke/rc-players/issues/1405)) ([efeeeb0](https://github.com/yschimke/rc-players/commit/efeeeb0447583c7d2597c242c53b585f1bc35ad0))
* attach the command line tools to each release ([#1430](https://github.com/yschimke/rc-players/issues/1430)) ([f54cb3d](https://github.com/yschimke/rc-players/commit/f54cb3d56d876857d415d0aed8aac6f3f44043db))
* build structured data on the generic extension hooks alone ([#1411](https://github.com/yschimke/rc-players/issues/1411)) ([993a9d8](https://github.com/yschimke/rc-players/commit/993a9d8737982cbb27ddae1eefad971acb7774ea))
* cameras and videos inside a document ([#1451](https://github.com/yschimke/rc-players/issues/1451)) ([71f9b96](https://github.com/yschimke/rc-players/commit/71f9b96f6a69aae272591286b67a14d76627012c))
* command line tools for documents and streams (rccat, rcinfo, rclint, rcdiff, rcpatch, rc2kt) ([#1413](https://github.com/yschimke/rc-players/issues/1413)) ([2be76c1](https://github.com/yschimke/rc-players/commit/2be76c13f363e93ee9e6895c9bb3b62a2f42f604))
* **conformance:** publish the conformance corpus as a TestBalloon suite ([#1393](https://github.com/yschimke/rc-players/issues/1393)) ([0baefa9](https://github.com/yschimke/rc-players/commit/0baefa9e3ad9b84e8e594650b5cbcdbfaece4f38))
* create and edit documents in native Linux code ([#1406](https://github.com/yschimke/rc-players/issues/1406)) ([2aae731](https://github.com/yschimke/rc-players/commit/2aae73168c22ee5f356af61e8f5f330643f89164))
* **creation:** centre a framed stack's children as SwiftUI ([#1464](https://github.com/yschimke/rc-players/issues/1464)) ([aac2e85](https://github.com/yschimke/rc-players/commit/aac2e85d0727db37c79cc198b1b66f83a93f0302))
* **creation:** Compose Foundation's particle API ([#1473](https://github.com/yschimke/rc-players/issues/1473)) ([df60c1b](https://github.com/yschimke/rc-players/commit/df60c1b59870cd4fd955ffb80450f472b964fd03))
* **creation:** ForEach takes SwiftUI's id ([#1409](https://github.com/yschimke/rc-players/issues/1409)) ([00497d0](https://github.com/yschimke/rc-players/commit/00497d0187b0e0c19a03882f2790127f1f5c7670))
* **creation:** particles, meshes and shaders for AndroidX's creation library ([#1476](https://github.com/yschimke/rc-players/issues/1476)) ([617d54f](https://github.com/yschimke/rc-players/commit/617d54fb39b037c2c2fb5b310df0c5e784fa4930))
* documents over a database's live queries ([#1428](https://github.com/yschimke/rc-players/issues/1428)) ([ae3fe48](https://github.com/yschimke/rc-players/commit/ae3fe48a1fce1b16936f7d9367751f19f1466e24))
* draw a host's readings as graphs with a time series extension ([#1452](https://github.com/yschimke/rc-players/issues/1452)) ([3e0f726](https://github.com/yschimke/rc-players/commit/3e0f7266f810de1985e8939bc52c3b65a87e4f15))
* edit structured data live beside its card, on the desktop ([#1442](https://github.com/yschimke/rc-players/issues/1442)) ([20cd0a4](https://github.com/yschimke/rc-players/commit/20cd0a4a11c379d0c8ba9dcc75898e31610b7d38))
* extension updates in a stream, by version or flattened ([#1425](https://github.com/yschimke/rc-players/issues/1425)) ([3f8e5f8](https://github.com/yschimke/rc-players/commit/3f8e5f82041f7ad2f0b2c5fcfe9afc0a86518541))
* **extensions:** lower extensions to built-in operations ([#1459](https://github.com/yschimke/rc-players/issues/1459)) ([2640bbb](https://github.com/yschimke/rc-players/commit/2640bbb410d8dabe7e615d4f426aaf0adb919d64))
* find what changed between two JSON values, and what a document reads ([#1448](https://github.com/yschimke/rc-players/issues/1448)) ([8f67a34](https://github.com/yschimke/rc-players/commit/8f67a34fd21e729b2b069e44f62b030d105e953a))
* give the rows of a structured data list a default key ([#1441](https://github.com/yschimke/rc-players/issues/1441)) ([41641c9](https://github.com/yschimke/rc-players/commit/41641c9db3b2c3a4136caa31711c1844e5ebb63b))
* input controls take the document's own colours ([#1434](https://github.com/yschimke/rc-players/issues/1434)) ([28f8c48](https://github.com/yschimke/rc-players/commit/28f8c48ac70d8b10b511bee0e54b11e2bf41c2d7))
* json2rc and rc2json, with AndroidX's own JSON code ([#1420](https://github.com/yschimke/rc-players/issues/1420)) ([f60c8f9](https://github.com/yschimke/rc-players/commit/f60c8f913cbb4c9b9b843a6f0637da7dff1acdc2))
* let an extension rewrite the document it plays, and give each copy its own state ([#1412](https://github.com/yschimke/rc-players/issues/1412)) ([79925a1](https://github.com/yschimke/rc-players/commit/79925a18c1cd83d5c2186445ee6d6aa2b2d286d9))
* optimistic updates in a reactive document ([#1446](https://github.com/yschimke/rc-players/issues/1446)) ([67c9534](https://github.com/yschimke/rc-players/commit/67c953489ef4a84598382b3ccd09eb0c607cf206))
* **player:** take extensions as a parameter, not a composition local ([#1438](https://github.com/yschimke/rc-players/issues/1438)) ([81e086e](https://github.com/yschimke/rc-players/commit/81e086ede4053feeded358506b91d949f940f088))
* publish the live media, time series, localised text and part visibility extensions ([#1458](https://github.com/yschimke/rc-players/issues/1458)) ([375172d](https://github.com/yschimke/rc-players/commit/375172d1cad2e2dfeddc908d0d4620a59170617c))
* rcedit data, a document with structured data made plain ([#1443](https://github.com/yschimke/rc-players/issues/1443)) ([11f6b47](https://github.com/yschimke/rc-players/commit/11f6b478b6bf486b9f7832686ecaff18b1368018))
* rcedit, edits that have names ([#1416](https://github.com/yschimke/rc-players/issues/1416)) ([69b99d2](https://github.com/yschimke/rc-players/commit/69b99d27673b36477799a47a7542a0bf94bee4c1))
* rcq, jq for documents ([#1422](https://github.com/yschimke/rc-players/issues/1422)) ([7159108](https://github.com/yschimke/rc-players/commit/71591086b72e33c2641297db10357cf2a8e7fb7a))
* rcrender, a picture of a document ([#1419](https://github.com/yschimke/rc-players/issues/1419)) ([461a5a5](https://github.com/yschimke/rc-players/commit/461a5a50d70abe2c5223084fdea82eb5d2e3f2af))
* rcsed and rcawk, sed and awk for documents ([#1415](https://github.com/yschimke/rc-players/issues/1415)) ([4036cbc](https://github.com/yschimke/rc-players/commit/4036cbc7b47469a150b772dc8a7dbcd9aaed2888))
* rcsocat and rctar, to connect and keep streams ([#1418](https://github.com/yschimke/rc-players/issues/1418)) ([a5805c0](https://github.com/yschimke/rc-players/commit/a5805c0946d340a091ab23bae1f63d43fcdc50e2))
* **reactive:** make optimistic updates again on top of new data ([#1450](https://github.com/yschimke/rc-players/issues/1450)) ([07f81b7](https://github.com/yschimke/rc-players/commit/07f81b778b5505c945d38f2dcc68c56415b65b49))
* report which parts of a document were seen ([#1454](https://github.com/yschimke/rc-players/issues/1454)) ([9c93c21](https://github.com/yschimke/rc-players/commit/9c93c21e4a957ab544172e74a6e76d8ade45c0fb))
* scripts that localize a card, show a SQL query, and print a card for each person ([#1421](https://github.com/yschimke/rc-players/issues/1421)) ([06c8c36](https://github.com/yschimke/rc-players/commit/06c8c36df784899421bde7f862960008958140b1))
* text in the reader's language, as an extension ([#1453](https://github.com/yschimke/rc-players/issues/1453)) ([437b340](https://github.com/yschimke/rc-players/commit/437b3401f0220dc7291ad4c458e813d041506b43))
* the time between two instants, as localised text and as a number ([#1456](https://github.com/yschimke/rc-players/issues/1456)) ([4b5df96](https://github.com/yschimke/rc-players/commit/4b5df964ed35d89e865b2982dd8f41eed120ca76))
* vendor (OEM) operations in creation and the player ([#1408](https://github.com/yschimke/rc-players/issues/1408)) ([a0feb49](https://github.com/yschimke/rc-players/commit/a0feb49b3044b04042ece39492a0c2214d2d8866))


### Bug Fixes

* **appkit:** a render off screen takes no window from WindowServer ([#1426](https://github.com/yschimke/rc-players/issues/1426)) ([6757163](https://github.com/yschimke/rc-players/commit/6757163a773338ebace9ef8859efc6d3b194cb45))
* **appkit:** run every accessibility press of a button ([#1404](https://github.com/yschimke/rc-players/issues/1404)) ([067db91](https://github.com/yschimke/rc-players/commit/067db91d214eebe5d7ee22283dc8b0ad3c6ef00e))
* **appkit:** VoiceOver reads and presses only what is displayed ([#1433](https://github.com/yschimke/rc-players/issues/1433)) ([c6f1adb](https://github.com/yschimke/rc-players/commit/c6f1adbf0302ca45746bbf9c58763224d720bd48))
* **conformance:** keep the record of golds the runner skipped ([#1399](https://github.com/yschimke/rc-players/issues/1399)) ([b2144ab](https://github.com/yschimke/rc-players/commit/b2144ab9e72f941a13ed0a128e63166e6a2ac6cb))
* **creation:** deliver the end of a stream whose content fails ([#1396](https://github.com/yschimke/rc-players/issues/1396)) ([61ddd20](https://github.com/yschimke/rc-players/commit/61ddd20d5099ecf38744844f41ab1a2aaa965189))
* **creation:** embed the pictures of a live document session ([#1429](https://github.com/yschimke/rc-players/issues/1429)) ([9d75a94](https://github.com/yschimke/rc-players/commit/9d75a94b64a3633d7afc227069d8720b98726299))
* **creation:** give a streamed document's computed colours the ids they have ([#1414](https://github.com/yschimke/rc-players/issues/1414)) ([0e2cea8](https://github.com/yschimke/rc-players/commit/0e2cea8b297a1d977e4d570c8f9bd72729c28a31))
* **creation:** give arrays ids that players read as arrays ([#1477](https://github.com/yschimke/rc-players/issues/1477)) ([6c77f42](https://github.com/yschimke/rc-players/commit/6c77f4200fe67f2a9c0f2afc9e5baa980b2d01c9))
* **deps:** update dependency com.google.testparameterinjector:test-parameter-injector to v1.26 ([#1465](https://github.com/yschimke/rc-players/issues/1465)) ([2a4478c](https://github.com/yschimke/rc-players/commit/2a4478cc32f09931a3802f5e6e3c76d1fc5d8c80))
* **deps:** update rust crate serde_json to v1.0.158 ([#1469](https://github.com/yschimke/rc-players/issues/1469)) ([0a74b4b](https://github.com/yschimke/rc-players/commit/0a74b4b44d7855ef531246c6807b5a46e77cfd61))
* **deps:** update rust crate smallvec to v1.16.8 ([#1474](https://github.com/yschimke/rc-players/issues/1474)) ([c6d4399](https://github.com/yschimke/rc-players/commit/c6d43998dc954a1d8f978ef880424b53608a857b))
* **deps:** update rust crate thiserror to v2.0.27 ([#1436](https://github.com/yschimke/rc-players/issues/1436)) ([a4d7ce6](https://github.com/yschimke/rc-players/commit/a4d7ce6d14f8d6097b1fd955478a2e150e47f4a3))
* **deps:** update rust crate thiserror to v2.0.28 ([#1470](https://github.com/yschimke/rc-players/issues/1470)) ([f60d8bb](https://github.com/yschimke/rc-players/commit/f60d8bb2c8b52b1738b12bf775a3aecc3efd281c))
* **deps:** update rust crate thiserror to v2.0.30 ([#1480](https://github.com/yschimke/rc-players/issues/1480)) ([54bffe8](https://github.com/yschimke/rc-players/commit/54bffe8ec2ead70898e4f57558ed6de74b48322b))
* **edit-stream:** refuse a damaged changeset the same way on every target ([#1395](https://github.com/yschimke/rc-players/issues/1395)) ([02675d0](https://github.com/yschimke/rc-players/commit/02675d0a04eeac3dac667caf8df3feb7ddd66d24))
* **edit:** write what Android 16's widget player reads another way ([#1401](https://github.com/yschimke/rc-players/issues/1401)) ([200f179](https://github.com/yschimke/rc-players/commit/200f179f51c95e1020c53aed6f4bf9e186ba3205))
* **ios:** scale a picture as its document says ([#1457](https://github.com/yschimke/rc-players/issues/1457)) ([1bf5152](https://github.com/yschimke/rc-players/commit/1bf515238080183c43c21ee14845ee40c01cd7b2))
* **player:** build the iPhone player with Swift 6.1 again ([#1467](https://github.com/yschimke/rc-players/issues/1467)) ([f36f363](https://github.com/yschimke/rc-players/commit/f36f3637e4448093bd172ce5c747bb7f5210392f))
* **player:** scale pictures on the Mac by all eight scale types ([#1463](https://github.com/yschimke/rc-players/issues/1463)) ([6efb41e](https://github.com/yschimke/rc-players/commit/6efb41ec4f9b30ce4700358ce25bd00387662401))
* **player:** springs on the Swift players move as AndroidX's ([#1462](https://github.com/yschimke/rc-players/issues/1462)) ([7705a40](https://github.com/yschimke/rc-players/commit/7705a40a4ee6e6006abdcd6315efc21ae05589b8))
* the packed command line tools work on a bare Linux server ([#1432](https://github.com/yschimke/rc-players/issues/1432)) ([ef0ab47](https://github.com/yschimke/rc-players/commit/ef0ab4708e78fd09b6abe8e5f68352bfa7ab03f3))
* the TypeScript player reads bitmap fonts and sets every value of a name ([#1475](https://github.com/yschimke/rc-players/issues/1475)) ([c7c4978](https://github.com/yschimke/rc-players/commit/c7c4978c4d53778aa20b5f84993d3c9a8a7f0512))
* **uikit:** a text keeps the alpha of its colour ([#1437](https://github.com/yschimke/rc-players/issues/1437)) ([f01144f](https://github.com/yschimke/rc-players/commit/f01144fc21d70eb3d8dcd5a4d6333aaa01b51959))
* **uikit:** start an animation at the tap that causes it ([#1479](https://github.com/yschimke/rc-players/issues/1479)) ([a4dc531](https://github.com/yschimke/rc-players/commit/a4dc531ed72f5201beb2322739acaf921a85a677))
* **widget:** keep an icon Android 16's launcher would drop ([#1403](https://github.com/yschimke/rc-players/issues/1403)) ([0e35624](https://github.com/yschimke/rc-players/commit/0e356244eee932339667b86c3fb0ee71a9cf5207))


### Performance Improvements

* **appkit:** a content wrapper with nothing of its own gets no view ([#1440](https://github.com/yschimke/rc-players/issues/1440)) ([95b6872](https://github.com/yschimke/rc-players/commit/95b68727cab874dbf30f2fa9ca2c76ecb6e77a10))
* **baseline-profile:** refresh Android baseline profiles ([#1410](https://github.com/yschimke/rc-players/issues/1410)) ([6ffd6b8](https://github.com/yschimke/rc-players/commit/6ffd6b862c81a87695e093e3df37b04c127ef721))
* **compose:** don't settle a first layout for sizes only a drawing reads ([#1417](https://github.com/yschimke/rc-players/issues/1417)) ([1984c53](https://github.com/yschimke/rc-players/commit/1984c53bad9fbdc8154e14ca3729138c4d958ed1))
* **creation:** write a document without a copy of its operations ([#1478](https://github.com/yschimke/rc-players/issues/1478)) ([8cc3fbe](https://github.com/yschimke/rc-players/commit/8cc3fbec24d81ec23972b1e4042a70f8e84183a1))
* **player:** open documents on the Mac faster by adding views from the top down ([#1461](https://github.com/yschimke/rc-players/issues/1461)) ([6b43523](https://github.com/yschimke/rc-players/commit/6b4352307302dd78641cadb28ad65a983aa46dce))
* **player:** rewrite only what an extension's update changed ([#1423](https://github.com/yschimke/rc-players/issues/1423)) ([113876d](https://github.com/yschimke/rc-players/commit/113876d27e55d75f9b3b9fc20e27fffadc06939c))
* **player:** Swift documents open faster ([#1449](https://github.com/yschimke/rc-players/issues/1449)) ([42165cc](https://github.com/yschimke/rc-players/commit/42165ccb4078aaa9f5fe63d912c060e7eef2832e))
* **swift:** make fewer temporary objects while writing a document ([#1471](https://github.com/yschimke/rc-players/issues/1471)) ([6923bbe](https://github.com/yschimke/rc-players/commit/6923bbef763f26c8b74f8287dba25dfe9670df43))

## [4.22.0](https://github.com/yschimke/rc-players/compare/v4.21.3...v4.22.0) (2026-12-26)


### Features

* **creation:** align a view in its frame as SwiftUI does ([#1380](https://github.com/yschimke/rc-players/issues/1380)) ([6e064f7](https://github.com/yschimke/rc-players/commit/6e064f7d74f68aa8eb6bf4f60233acd92687f068))
* **creation:** choose a text by a condition with RemoteBool.select ([#1378](https://github.com/yschimke/rc-players/issues/1378)) ([a3c2562](https://github.com/yschimke/rc-players/commit/a3c25623971176e9d73b01ddb1a53a6685718f57))
* **creation:** make RemoteColor.opacity work like SwiftUI's ([#1381](https://github.com/yschimke/rc-players/issues/1381)) ([aaf7a11](https://github.com/yschimke/rc-players/commit/aaf7a112e399065323381d9441c1574a7b2f703a))
* **creation:** space RemoteHStack members as SwiftUI does ([#1382](https://github.com/yschimke/rc-players/issues/1382)) ([28f8900](https://github.com/yschimke/rc-players/commit/28f8900979fa2a1467cad974ea8a85eedf8318d0))
* **js:** draw many cards from one prepared document ([#1370](https://github.com/yschimke/rc-players/issues/1370)) ([1e59705](https://github.com/yschimke/rc-players/commit/1e59705e8e06d837aa7a9b134c7ec2cd9eaf6254))


### Bug Fixes

* **benchmark:** start the AOT benchmark's app on Android 14 ([#1366](https://github.com/yschimke/rc-players/issues/1366)) ([8622983](https://github.com/yschimke/rc-players/commit/8622983062b75f38418d526c495d40bd8f7f3e97))
* **creation:** bind a canvas's size where AndroidX finds it ([#1379](https://github.com/yschimke/rc-players/issues/1379)) ([ba944b8](https://github.com/yschimke/rc-players/commit/ba944b8851eaec06064f18d4c1e8e126c0d184e7))
* **creation:** open default and adaptive colours in AndroidX ([#1383](https://github.com/yschimke/rc-players/issues/1383)) ([dcf733b](https://github.com/yschimke/rc-players/commit/dcf733b67c5b5886637a593768e3256ad52c3b67))
* **js:** draw joined text whole, and once per batch of changes ([#1368](https://github.com/yschimke/rc-players/issues/1368)) ([b45f3a5](https://github.com/yschimke/rc-players/commit/b45f3a57008dcd082dcd08619bcbda2d53d626ca))
* **js:** keep heavily damped springs stable ([#1372](https://github.com/yschimke/rc-players/issues/1372)) ([773c2a3](https://github.com/yschimke/rc-players/commit/773c2a32e6268404f1a335bd6b480699c9f9b65d))
* **js:** settle springs and size inputs for the screen ([#1371](https://github.com/yschimke/rc-players/issues/1371)) ([e2e4952](https://github.com/yschimke/rc-players/commit/e2e495211362e76372aff9d829a53b1175f0136b))
* **player:** a tap runs only the innermost click of a component ([#1384](https://github.com/yschimke/rc-players/issues/1384)) ([9880f91](https://github.com/yschimke/rc-players/commit/9880f91dfcd0132e4ec33105a07b6460d5cf9993))
* **player:** draw CSS font weights as Apple's named weights ([#1377](https://github.com/yschimke/rc-players/issues/1377)) ([5a59f59](https://github.com/yschimke/rc-players/commit/5a59f59ed9f8d291df655f7469eadd334e2c7fe5))
* **rc-creation:** key constant floats by bits and texts by bytes, as AndroidX ([#1376](https://github.com/yschimke/rc-players/issues/1376)) ([869f8c0](https://github.com/yschimke/rc-players/commit/869f8c0a5c9f5da314b3e5fb75f3bc5eb794c4d5))
* size input form fields in dp so dense screens show them whole ([#1375](https://github.com/yschimke/rc-players/issues/1375)) ([bb027e2](https://github.com/yschimke/rc-players/commit/bb027e23fab81a9a0b5fa3a8bb398f0d7f0a9b1f))


### Performance Improvements

* **js:** draw moving cards less often while a page is late ([#1374](https://github.com/yschimke/rc-players/issues/1374)) ([6ebc1c3](https://github.com/yschimke/rc-players/commit/6ebc1c31a705a6a24bed48f773eb1f036b34b380))

## [4.21.3](https://github.com/yschimke/rc-players/compare/v4.21.2...v4.21.3) (2026-12-25)


### Bug Fixes

* build the published libraries for Kotlin 2.2 ([#1358](https://github.com/yschimke/rc-players/issues/1358)) ([23c1533](https://github.com/yschimke/rc-players/commit/23c1533ad472f5b058e6ed92a66cca8d129b9ffe))
* **compose:** drop a player's settling trees within its first frame ([#1344](https://github.com/yschimke/rc-players/issues/1344)) ([2bf4cf3](https://github.com/yschimke/rc-players/commit/2bf4cf34f4e1a589695c81570ad938b3f6301e9a))
* draw labels whose colour a canvas defines in older documents ([#1360](https://github.com/yschimke/rc-players/issues/1360)) ([819ac45](https://github.com/yschimke/rc-players/commit/819ac45fe72b5debe784566eb3f9f5af8467279d))
* **embedded:** keep player state across edits ([#1349](https://github.com/yschimke/rc-players/issues/1349)) ([2427b79](https://github.com/yschimke/rc-players/commit/2427b799f10efa5de73d5128b96838e658f0c974))
* refuse every damaged operation with an RcWireException ([#1362](https://github.com/yschimke/rc-players/issues/1362)) ([4ed2777](https://github.com/yschimke/rc-players/commit/4ed27776ea45d1cc8ef2776d5ed92f676a053a4c))
* stop publishing native macOS libraries to Maven Central ([#1347](https://github.com/yschimke/rc-players/issues/1347)) ([ca7835f](https://github.com/yschimke/rc-players/commit/ca7835f4262d6ebce0048dd391068ba442660ab9))
* **widgets:** draw data-driven text colours and widths, and route taps with metadata ([#1357](https://github.com/yschimke/rc-players/issues/1357)) ([eb302e0](https://github.com/yschimke/rc-players/commit/eb302e07fe920b635f9cae8563bb32084e6618b6))
* **widgets:** measure a Wear widget's drawing where it is drawn ([#1348](https://github.com/yschimke/rc-players/issues/1348)) ([d18af80](https://github.com/yschimke/rc-players/commit/d18af809f8d8eeb70938652cffa193577cfe9d9d))


### Performance Improvements

* **baseline-profile:** refresh Android baseline profiles ([#1365](https://github.com/yschimke/rc-players/issues/1365)) ([6c71f66](https://github.com/yschimke/rc-players/commit/6c71f66c5161c32b59f257c2b17f636237565d38))

## [4.21.2](https://github.com/yschimke/rc-players/compare/v4.21.1...v4.21.2) (2026-12-23)


### Bug Fixes

* **compose:** stop a settled player laying itself out on every frame ([#1343](https://github.com/yschimke/rc-players/issues/1343)) ([ab508f2](https://github.com/yschimke/rc-players/commit/ab508f2032d005a15118c2d0bc195bfbe44dea0a))
* **deps:** update rust crate thiserror to v2.0.24 ([#1341](https://github.com/yschimke/rc-players/issues/1341)) ([e8d61e6](https://github.com/yschimke/rc-players/commit/e8d61e61a13ea4f2f296c52c64d4483fdedce940))
* **swift:** draw loaded images whole and give a nested tap one handler ([#1340](https://github.com/yschimke/rc-players/issues/1340)) ([5b50d37](https://github.com/yschimke/rc-players/commit/5b50d374e169e16278d5d782230ada474edbb866))

## [4.21.1](https://github.com/yschimke/rc-players/compare/v4.21.0...v4.21.1) (2026-12-23)


### Bug Fixes

* **deps:** update rust crate thiserror to v2.0.23 ([#1335](https://github.com/yschimke/rc-players/issues/1335)) ([e30a70a](https://github.com/yschimke/rc-players/commit/e30a70a785c80879a6aa51e23dc076084cd1b908))

## [4.21.0](https://github.com/yschimke/rc-players/compare/v4.20.0...v4.21.0) (2026-12-22)


### Features

* **edit:** draw graphics layers as still images for players that can't ([#1332](https://github.com/yschimke/rc-players/issues/1332)) ([aa64a7a](https://github.com/yschimke/rc-players/commit/aa64a7a2ba2330d58e11a659e759e323fe28501f))

## [4.20.0](https://github.com/yschimke/rc-players/compare/v4.19.0...v4.20.0) (2026-12-21)


### Features

* **edit:** add withoutExpressionAnimations and flattenGraphicsLayers passes ([#1327](https://github.com/yschimke/rc-players/issues/1327)) ([f7010c3](https://github.com/yschimke/rc-players/commit/f7010c364c9c0b504b74f7aa51b582ab7838c12a))
* **edit:** rasterize static labels selected by resolved text style ([#1331](https://github.com/yschimke/rc-players/issues/1331)) ([bdb547d](https://github.com/yschimke/rc-players/commit/bdb547d6f0dffcd9bdc7e69443c859f430ae58d2))


### Bug Fixes

* **compose:** snap siblings with motion disabled and exercise 3D in conformance ([#1324](https://github.com/yschimke/rc-players/issues/1324)) ([912ffc9](https://github.com/yschimke/rc-players/commit/912ffc9ff8afc0fec736e6c8783aa0930d2b4af6))
* **edit:** exclude string and blob payloads from mentionedValues scan ([#1328](https://github.com/yschimke/rc-players/issues/1328)) ([dc8777e](https://github.com/yschimke/rc-players/commit/dc8777e99b8961dfefb6b898a638087cd803efaf))
* **edit:** omit disabled root animation specs for Wear widgets ([#1329](https://github.com/yschimke/rc-players/issues/1329)) ([e1bf6a9](https://github.com/yschimke/rc-players/commit/e1bf6a9366d927f72936eb2455bc0a90fba14482))
* **runtime:** match AndroidX RunAction handling during paint ([#1326](https://github.com/yschimke/rc-players/issues/1326)) ([4c0a621](https://github.com/yschimke/rc-players/commit/4c0a621ba9b9aab675a0ca09208e8bfe432bb952))

## [4.19.0](https://github.com/yschimke/rc-players/compare/v4.18.2...v4.19.0) (2026-12-21)


### Features

* **widgets:** render launcher snapshots with clickable regions ([#1321](https://github.com/yschimke/rc-players/issues/1321)) ([1203ed2](https://github.com/yschimke/rc-players/commit/1203ed217388accadaeccfd593585240d7133901))


### Bug Fixes

* **conformance:** compare implicit scroll offsets and report reference coverage ([#1322](https://github.com/yschimke/rc-players/issues/1322)) ([7347338](https://github.com/yschimke/rc-players/commit/73473388d66784e9af3c382b6bd89f90aa76da63))
* **conformance:** sample Compose animations at requested millisecond offsets ([#1323](https://github.com/yschimke/rc-players/issues/1323)) ([f0bc52d](https://github.com/yschimke/rc-players/commit/f0bc52db3ec5c40a428eea30c673019bbb6fc3e7))
* **deps:** update dependency org.jspecify:jspecify to v1.0.1 ([#1230](https://github.com/yschimke/rc-players/issues/1230)) ([0eeb5fa](https://github.com/yschimke/rc-players/commit/0eeb5fa2f32b1e3d82c049197bbd3e70f1317223))
* **deps:** update rune to 30687b4 ([#1311](https://github.com/yschimke/rc-players/issues/1311)) ([714f8b5](https://github.com/yschimke/rc-players/commit/714f8b509f62d7331f262a72135220c8554cfbd1))
* **edit:** preserve embedded links and detect display reads in macros ([#1317](https://github.com/yschimke/rc-players/issues/1317)) ([874f1af](https://github.com/yschimke/rc-players/commit/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53))
* **player:** keep the earliest pending WakeIn deadline ([#1315](https://github.com/yschimke/rc-players/issues/1315)) ([e065068](https://github.com/yschimke/rc-players/commit/e065068f9c71fc05c5cd7b54a8652ad0d8cc4c72))
* **player:** publish coherent live versions and preserve declaration order ([#1319](https://github.com/yschimke/rc-players/issues/1319)) ([67b4886](https://github.com/yschimke/rc-players/commit/67b48869131dd4de429210191885519a5085555a))
* **player:** restart frame loops when a live stream replaces its state ([#1314](https://github.com/yschimke/rc-players/issues/1314)) ([20a6d27](https://github.com/yschimke/rc-players/commit/20a6d2758ee47a9f627ca867ae27487f7791dc8c))
* **runtime:** restore document dimensions after clearing a host image ([#1313](https://github.com/yschimke/rc-players/issues/1313)) ([118ddbd](https://github.com/yschimke/rc-players/commit/118ddbd9b285df47d8b04a053866cea4be00b725))
* **stream:** recover missed final updates and escalate failed replays ([#1318](https://github.com/yschimke/rc-players/issues/1318)) ([4484473](https://github.com/yschimke/rc-players/commit/448447386eb6de0d214b37cfa609ffdaa48f43e2))

## [4.18.2](https://github.com/yschimke/rc-players/compare/v4.18.1...v4.18.2) (2026-12-20)


### Bug Fixes

* **player:** drop the wasted startup frame; add wasted-frame detection and the idle budget DSL ([#1300](https://github.com/yschimke/rc-players/issues/1300)) ([a71876f](https://github.com/yschimke/rc-players/commit/a71876f3d0385c6f211d40bbde0236c5458ed67b))
* prevent font-scan crash on undecodable docs and decode TextInputLayout ([#1310](https://github.com/yschimke/rc-players/issues/1310)) ([ff805a6](https://github.com/yschimke/rc-players/commit/ff805a6f98758b16dc5d07a82bf1645797343160))


### Performance Improvements

* **baseline-profile:** refresh Android baseline profiles ([#1308](https://github.com/yschimke/rc-players/issues/1308)) ([de488a3](https://github.com/yschimke/rc-players/commit/de488a3406ac6d765c053047d0b192ca2ea672d1))
* **baseline-profile:** refresh profiles and schedule weekly updates ([#1306](https://github.com/yschimke/rc-players/issues/1306)) ([3a7b638](https://github.com/yschimke/rc-players/commit/3a7b638c375119f96156b9c8eea7e017613d3364))

## [4.18.1](https://github.com/yschimke/rc-players/compare/v4.18.0...v4.18.1) (2026-12-19)


### Bug Fixes

* **player:** draw each wake-in and next-frame request in one frame ([#1297](https://github.com/yschimke/rc-players/issues/1297)) ([b5e1bf2](https://github.com/yschimke/rc-players/commit/b5e1bf23de9887383a2fc376ee443ddea8f1c98a))
* **player:** report a host image's own size from ImageAttribute ([#1302](https://github.com/yschimke/rc-players/issues/1302)) ([0f99b1e](https://github.com/yschimke/rc-players/commit/0f99b1e428286d50a896eb8da57e036ec07f5360))
* **player:** tick a face that reads only minutes once a minute ([#1299](https://github.com/yschimke/rc-players/issues/1299)) ([54c3cd0](https://github.com/yschimke/rc-players/commit/54c3cd074d16494de5a75ec8fdccf52f5c640e9c))

## [4.18.0](https://github.com/yschimke/rc-players/compare/v4.17.0...v4.18.0) (2026-12-19)


### Features

* **edit:** lower DrawTextOnCircle a glyph at a time for players without it ([#1289](https://github.com/yschimke/rc-players/issues/1289)) ([b62a520](https://github.com/yschimke/rc-players/commit/b62a520de1c26238fcda2139b84b8e5c3a4054a5))
* hosts set a named bitmap as encoded bytes ([#1295](https://github.com/yschimke/rc-players/issues/1295)) ([7a8cbbf](https://github.com/yschimke/rc-players/commit/7a8cbbfb2766e6df4bf19f4a002b52606af09f5d))
* **trace:** frame and wake instrumentation with a virtual-time idle harness ([#1288](https://github.com/yschimke/rc-players/issues/1288)) ([7301d48](https://github.com/yschimke/rc-players/commit/7301d48a04432bd6446b7496c38e0004142155ec))
* **trace:** per-frame work counters ([#1293](https://github.com/yschimke/rc-players/issues/1293)) ([c21f2ac](https://github.com/yschimke/rc-players/commit/c21f2ac9549a48eef45333a9d9d05ea0fb18a53c))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.30.8 ([#1292](https://github.com/yschimke/rc-players/issues/1292)) ([d769b55](https://github.com/yschimke/rc-players/commit/d769b554e4233b272ac9b01c3e52057cc444905c))
* **edit:** keep text-on-circle lowering a no-op where the operation draws nothing ([#1290](https://github.com/yschimke/rc-players/issues/1290)) ([f5a5b6b](https://github.com/yschimke/rc-players/commit/f5a5b6b4952b0e4d84c10804beab6c40cf97ce84))
* **player:** draw each seconds tick in one frame ([#1296](https://github.com/yschimke/rc-players/issues/1296)) ([8683584](https://github.com/yschimke/rc-players/commit/8683584a9cd2df078a9a62b61defc7467dd860a8))
* **trace:** count work per player and keep reused text layouts in the hit history ([#1294](https://github.com/yschimke/rc-players/issues/1294)) ([f0fca09](https://github.com/yschimke/rc-players/commit/f0fca09ede11091a9a2d9418647433132d82af8d))

## [4.17.0](https://github.com/yschimke/rc-players/compare/v4.16.0...v4.17.0) (2026-12-19)


### Features

* **conformance-site:** show the pushback doc and toggles that set its failures aside ([#1283](https://github.com/yschimke/rc-players/issues/1283)) ([0729b5c](https://github.com/yschimke/rc-players/commit/0729b5c0bb9a45ae130e146de294262c76646910))


### Bug Fixes

* **conformance-site:** count state_layout_expandable_card's first switch as CMP's cross-fade ([#1286](https://github.com/yschimke/rc-players/issues/1286)) ([52dcfc4](https://github.com/yschimke/rc-players/commit/52dcfc418b386e2745d90a93f289fbc4cefb5aa9))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.52.0 ([#1281](https://github.com/yschimke/rc-players/issues/1281)) ([0510316](https://github.com/yschimke/rc-players/commit/051031623afc020d8c92c380b82a08699d8c7cb4))
* **deps:** update rust crate smallvec to v1.16.7 ([#1280](https://github.com/yschimke/rc-players/issues/1280)) ([cb249b3](https://github.com/yschimke/rc-players/commit/cb249b3ae72d02597c63ba85a90a4ac5c83b9b5a))
* **native-appkit:** play the golds AndroidX's own writer rebuilt ([#1269](https://github.com/yschimke/rc-players/issues/1269)) ([b5a79c4](https://github.com/yschimke/rc-players/commit/b5a79c4d57dc542cf85b1738b4ff76f76d15b857))
* **player:** stop the frame and report instead of throwing on bad document data ([#1285](https://github.com/yschimke/rc-players/issues/1285)) ([0c02b01](https://github.com/yschimke/rc-players/commit/0c02b016f1d8135664ace2c290fc5129fc218620))

## [4.16.0](https://github.com/yschimke/rc-players/compare/v4.15.0...v4.16.0) (2026-12-19)


### Features

* **creation:** write particle systems and impulses ([#1272](https://github.com/yschimke/rc-players/issues/1272)) ([f9df969](https://github.com/yschimke/rc-players/commit/f9df96904bd1f20f6e7018d89cbf78878d3c1b4e))
* **rc-creation:** @RemoteState, view-owned state as SwiftUI's @State ([#1248](https://github.com/yschimke/rc-players/issues/1248)) ([4cdb45c](https://github.com/yschimke/rc-players/commit/4cdb45cfddc252721bff9d014906ca5bf4821f98))
* **runtime:** shorten a reversed tween to the share it retraces ([#1271](https://github.com/yschimke/rc-players/issues/1271)) ([f7f6456](https://github.com/yschimke/rc-players/commit/f7f6456848ca348f8e72ac3bf106f7f0cbd10fb2))
* **swift:** measure version 5 on the UIKit player and a defaultMeasureVersion host option ([#1266](https://github.com/yschimke/rc-players/issues/1266)) ([084ef63](https://github.com/yschimke/rc-players/commit/084ef638c2b255f6d5519af090cc070df906d87e))


### Bug Fixes

* **appkit:** report a FitBox alternative given up as VISIBLE while its exit plays ([#1260](https://github.com/yschimke/rc-players/issues/1260)) ([854f69c](https://github.com/yschimke/rc-players/commit/854f69c8d81506eec00e07a957da20459e4b1147))
* **deps:** update dependency androidx.activity:activity-compose to v1.13.1 ([#1275](https://github.com/yschimke/rc-players/issues/1275)) ([60e92a7](https://github.com/yschimke/rc-players/commit/60e92a77193209c5e02555975cc665554beb9288))
* **deps:** update dependency com.squareup:kotlinpoet to v2.5.0 ([#1277](https://github.com/yschimke/rc-players/issues/1277)) ([49d82db](https://github.com/yschimke/rc-players/commit/49d82db20226bebc4db918319f4baca51bf49f82))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.30.6 ([#1276](https://github.com/yschimke/rc-players/issues/1276)) ([40b1055](https://github.com/yschimke/rc-players/commit/40b10555251ccd8976fd1bfbccc27bb39e7bdcf1))
* **native-appkit:** draw DrawTextOnPath along its path ([#1262](https://github.com/yschimke/rc-players/issues/1262)) ([5a615e8](https://github.com/yschimke/rc-players/commit/5a615e82cfd647d10fefa3f832015f2e67162c2b))
* **native-appkit:** measure autosized CoreText blocks as the reference does ([#1270](https://github.com/yschimke/rc-players/issues/1270)) ([09b78ac](https://github.com/yschimke/rc-players/commit/09b78ac92847c67dc6e83c4c2833d8442affd000))
* **native-appkit:** pan anchored text vertically by its ink, as AndroidX does ([#1263](https://github.com/yschimke/rc-players/issues/1263)) ([f58c5e6](https://github.com/yschimke/rc-players/commit/f58c5e605442473a0c6d9a219835aca2940c1f92))
* **swift:** keep the static path while a visibility change only reports ([#1265](https://github.com/yschimke/rc-players/issues/1265)) ([fe7beff](https://github.com/yschimke/rc-players/commit/fe7beff1118d51d4b17afecc6f1ff1a0c526d84f))

## [4.15.0](https://github.com/yschimke/rc-players/compare/v4.14.0...v4.15.0) (2026-12-18)


### Features

* add AndroidX 1.0.0-alpha26 property bundle and easing parity across players ([#1264](https://github.com/yschimke/rc-players/issues/1264)) ([fb61654](https://github.com/yschimke/rc-players/commit/fb61654a97ced26d24058f492cca65cf8207ab13))
* **creation:** sync vendored CMP creation, Wear Material3, and embedded player to AndroidX alpha26 ([#1259](https://github.com/yschimke/rc-players/issues/1259)) ([371b361](https://github.com/yschimke/rc-players/commit/371b36191d378b6e8900488ea92b3cb98afa8451))
* **players:** let hosts choose the measure version of an undeclared document ([#1267](https://github.com/yschimke/rc-players/issues/1267)) ([7cd67bf](https://github.com/yschimke/rc-players/commit/7cd67bf9c7f41b5fa40272119f995cb17d4a15f5))
* **rc-creation-apple-ui:** RemoteToggle with a title and a binding ([#1241](https://github.com/yschimke/rc-players/issues/1241)) ([4bce8bd](https://github.com/yschimke/rc-players/commit/4bce8bde424eacb388c0fc167f63f57548c2533b))


### Bug Fixes

* **compose:** a measure version 5 FitBox keeps its alternatives' own visibility ([#1254](https://github.com/yschimke/rc-players/issues/1254)) ([f1516a8](https://github.com/yschimke/rc-players/commit/f1516a827f4d3b8510fc66e232b0024172adbdc3))
* **conformance:** keep the cmp lane's frame clock on the reference time across advance_time ([#1253](https://github.com/yschimke/rc-players/issues/1253)) ([9b92cab](https://github.com/yschimke/rc-players/commit/9b92cab5ccb8915488923b45c49640518fdd1189))
* **deps:** update dependency playwright to v1.66.1 ([#1256](https://github.com/yschimke/rc-players/issues/1256)) ([7b742ae](https://github.com/yschimke/rc-players/commit/7b742aec5333cecedc26959383cfe8a9e68547a0))
* restart reversed custom visibility tracks and paint the cmp lane at reference time ([#1261](https://github.com/yschimke/rc-players/issues/1261)) ([ae7654a](https://github.com/yschimke/rc-players/commit/ae7654ac342135a544a50aee67a97b68b86d901d))


### Performance Improvements

* **compose:** provide only the composition locals a component changes ([#1268](https://github.com/yschimke/rc-players/issues/1268)) ([dee7d65](https://github.com/yschimke/rc-players/commit/dee7d652632dea688cea0fd3fff11035dc6a9795))

## [4.14.0](https://github.com/yschimke/rc-players/compare/v4.13.3...v4.14.0) (2026-12-17)


### Features

* **appkit:** refine bound geometry as AndroidX and keep the last good frame on a refused pass ([#1176](https://github.com/yschimke/rc-players/issues/1176)) ([a8b404a](https://github.com/yschimke/rc-players/commit/a8b404a23c3bf9ff1d723b5d75a305acea541384))
* **core:** play a plain single-line TextInputLayout as the box it extends ([#1170](https://github.com/yschimke/rc-players/issues/1170)) ([14b1442](https://github.com/yschimke/rc-players/commit/14b1442545551118be990ea659dbe91721d523d7))
* **creation:** declare measure version 5 in written documents ([#1195](https://github.com/yschimke/rc-players/issues/1195)) ([ebf1fed](https://github.com/yschimke/rc-players/commit/ebf1fedf8a8e36305f51f9b9a150f1195c606a5b))
* **gpui:** lay out with measure version 5 by default ([#1190](https://github.com/yschimke/rc-players/issues/1190)) ([b564695](https://github.com/yschimke/rc-players/commit/b564695b2d0967e63a1f086ccaefffe4ef5e5593))
* **player:** apply every scroll modifier on a component, in chain order ([#1215](https://github.com/yschimke/rc-players/issues/1215)) ([a91eb12](https://github.com/yschimke/rc-players/commit/a91eb127ce3668605d9013d859cc843a75ec2dfc))
* **player:** lay out with measure version 5 by default ([#1191](https://github.com/yschimke/rc-players/issues/1191)) ([aba64fd](https://github.com/yschimke/rc-players/commit/aba64fd014a6889fe58996da3bd474b634383ba0))
* **rc-creation:** add RemoteBinding for host variables ([#1173](https://github.com/yschimke/rc-players/issues/1173)) ([d43556a](https://github.com/yschimke/rc-players/commit/d43556a2d08a71011955ea0aa7b7a844f1630550))
* **rc-player-aot:** Android libraries, custom components, Lottie and an on-device benchmark ([#1240](https://github.com/yschimke/rc-players/issues/1240)) ([1fd855d](https://github.com/yschimke/rc-players/commit/1fd855d86c376b101e3ad5c830538a1515851ebf))
* **rc-player-aot:** compile .rc documents ahead of time, with a direct-Compose POC ([#1232](https://github.com/yschimke/rc-players/issues/1232)) ([8424397](https://github.com/yschimke/rc-players/commit/84243973832f76ef42d4e3f1f1c81cf3a179bd70))
* **rc-player-aot:** ship player and compose modes through a published Gradle plugin ([#1238](https://github.com/yschimke/rc-players/issues/1238)) ([25cc0ec](https://github.com/yschimke/rc-players/commit/25cc0ec1465b7a623cf59c79caeb3e221f49f243))
* **swift:** give RemoteSpacer SwiftUI's minimum length ([#1169](https://github.com/yschimke/rc-players/issues/1169)) ([cebbc66](https://github.com/yschimke/rc-players/commit/cebbc6648d9d2bc51d2a9ec924ed5f29e87857ac))
* **swift:** measure version 5 by default on the AppKit player ([#1210](https://github.com/yschimke/rc-players/issues/1210)) ([156b0c3](https://github.com/yschimke/rc-players/commit/156b0c38a2389e90b1974fce335a2b767c5dc1d2))


### Bug Fixes

* **cmp:** size weighted children by their shares in row and column intrinsics ([#1242](https://github.com/yschimke/rc-players/issues/1242)) ([525eea4](https://github.com/yschimke/rc-players/commit/525eea40db5ed19cb15b2f3e56616390a35eb823))
* **compose:** hide a FitBox nothing fits in, and let alternatives and exiting components play their own exits ([#1246](https://github.com/yschimke/rc-players/issues/1246)) ([e1bbcda](https://github.com/yschimke/rc-players/commit/e1bbcdaabcab96cc04d00c7cc1e8338e5a27b5ff))
* **compose:** report a StateLayout's outgoing branch where it is drawn ([#1243](https://github.com/yschimke/rc-players/issues/1243)) ([3b6de17](https://github.com/yschimke/rc-players/commit/3b6de1761964014a7d7f93db16622531e1148361))
* **conformance:** count an absent class as 0 in the cmp ops:counts probe ([#1184](https://github.com/yschimke/rc-players/issues/1184)) ([bf223ac](https://github.com/yschimke/rc-players/commit/bf223ac28763c19f6bd3294858c3e1b3979e4f87))
* **conformance:** load the corpus font as RcTestBlock, falling back to Ahem ([#1178](https://github.com/yschimke/rc-players/issues/1178)) ([65c8459](https://github.com/yschimke/rc-players/commit/65c8459cfd40b9bf9716b06e019e2251638a0f1a))
* **core:** count a rootless document's top-level operations as AndroidX does ([#1172](https://github.com/yschimke/rc-players/issues/1172)) ([bc03ef1](https://github.com/yschimke/rc-players/commit/bc03ef15d59b01644bd1c6598f9f7eeb0a48bbe4))
* **creation:** apply every visibility modifier on a view ([#1168](https://github.com/yschimke/rc-players/issues/1168)) ([c462128](https://github.com/yschimke/rc-players/commit/c462128de0dba42cf0c2edf15243e4eddb4cf654))
* **creation:** write nothing for a RemoteSwitch with no states ([#1167](https://github.com/yschimke/rc-players/issues/1167)) ([684782d](https://github.com/yschimke/rc-players/commit/684782d4e1f6997e0af951bf5daf9928f08f185f))
* **deps:** update androidx ([#1216](https://github.com/yschimke/rc-players/issues/1216)) ([5554174](https://github.com/yschimke/rc-players/commit/55541743bdc070d9f8d81a5ca176055e60cdcc70))
* **deps:** update androidx ([#1231](https://github.com/yschimke/rc-players/issues/1231)) ([62f783b](https://github.com/yschimke/rc-players/commit/62f783bb143cc69cee9e17dc5283ed9bdba6b2b5))
* **deps:** update AndroidX Remote Compose to 1.0.0-alpha26 and Glance Wear to 1.0.0-alpha25 ([#1251](https://github.com/yschimke/rc-players/issues/1251)) ([203b2bc](https://github.com/yschimke/rc-players/commit/203b2bcc81f13f3ba1da7a6140145e5c036be7b7))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.50.0 ([#1202](https://github.com/yschimke/rc-players/issues/1202)) ([a289e22](https://github.com/yschimke/rc-players/commit/a289e22b8f0ae493847f7088fcea6e1de011a11c))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.51.0 ([#1245](https://github.com/yschimke/rc-players/issues/1245)) ([f1a6f41](https://github.com/yschimke/rc-players/commit/f1a6f41f701f0b9132883a873f3498098d275a59))
* **deps:** update ktor to v3.6.3 ([#1244](https://github.com/yschimke/rc-players/issues/1244)) ([c7397b6](https://github.com/yschimke/rc-players/commit/c7397b6a2242a95a32019bb367932cc503fba704))
* **gpui:** align linear children by alignBy lines under measure v5 ([#1192](https://github.com/yschimke/rc-players/issues/1192)) ([8697b94](https://github.com/yschimke/rc-players/commit/8697b949867f6874a2d222d76af5d53f90722e6a))
* **gpui:** animate measure v5 geometry like ComponentAnimation ([#1196](https://github.com/yschimke/rc-players/issues/1196)) ([0f0d938](https://github.com/yschimke/rc-players/commit/0f0d938b03b1cb1196985f528b7139bad8c6cb2a))
* **gpui:** hit-test clicks through modifier frames and z-order under measure v5 ([#1193](https://github.com/yschimke/rc-players/issues/1193)) ([fc81477](https://github.com/yschimke/rc-players/commit/fc81477063ca7a5311830a122b65f271a20d1cd3))
* **gpui:** lay DP documents out in device pixels like AndroidX ([#1198](https://github.com/yschimke/rc-players/issues/1198)) ([db504cd](https://github.com/yschimke/rc-players/commit/db504cd3a67e392a4fb92d0e3e8f59ab2aef75fd))
* **gpui:** lay out every shared-element slot during a StateLayout transition ([#1217](https://github.com/yschimke/rc-players/issues/1217)) ([e5d1855](https://github.com/yschimke/rc-players/commit/e5d1855e480b7e064c0cabfe0c9ade6f05a4f32a))
* **gpui:** match AndroidX on SKIP level, flow maxLines, canvas text baseline ([#1186](https://github.com/yschimke/rc-players/issues/1186)) ([db502d9](https://github.com/yschimke/rc-players/commit/db502d9c66e13607ba94865518b19887eaacce6d))
* **gpui:** port StateLayout shared-element transitions ([#1206](https://github.com/yschimke/rc-players/issues/1206)) ([18a19c7](https://github.com/yschimke/rc-players/commit/18a19c7bbd55be872a00f135a6a793506efd9810))
* **gpui:** port the ComponentAnimation presence track ([#1203](https://github.com/yschimke/rc-players/issues/1203)) ([8aa3728](https://github.com/yschimke/rc-players/commit/8aa3728a5ebb4f833bb7ce08733d66392d39f5da))
* **gpui:** publish scroll range and content dimension variables ([#1208](https://github.com/yschimke/rc-players/issues/1208)) ([4e02698](https://github.com/yschimke/rc-players/commit/4e026980dea37702a069aa7ffac9c8fe8262e0b6))
* **gpui:** record text drawn on a circle in the trace ([#1250](https://github.com/yschimke/rc-players/issues/1250)) ([19718e2](https://github.com/yschimke/rc-players/commit/19718e2cd0fe319a7fd40ab5edfe18a29ad460c6))
* **gpui:** report unsnapped root positions under measure v5 ([#1194](https://github.com/yschimke/rc-players/issues/1194)) ([8b572de](https://github.com/yschimke/rc-players/commit/8b572de113f67cf112f11c72240e7227344fed4f))
* **gpui:** seed shared-element visibility and nest their roots ([#1209](https://github.com/yschimke/rc-players/issues/1209)) ([3b7e011](https://github.com/yschimke/rc-players/commit/3b7e0118f594355529aa44eb660fb4fc6ef5b849))
* **gpui:** snap disabled ComponentAnimations and walk held subtrees ([#1204](https://github.com/yschimke/rc-players/issues/1204)) ([c91f277](https://github.com/yschimke/rc-players/commit/c91f27752274d99e8dd4c9d7c35573182c279d84))
* **gpui:** stroke with the paint's cap, join and miter limit ([#1218](https://github.com/yschimke/rc-players/issues/1218)) ([d39805c](https://github.com/yschimke/rc-players/commit/d39805c558368351159c408b233187764b667232))
* **gpui:** turn text-on-path glyphs to the path's tangent ([#1219](https://github.com/yschimke/rc-players/issues/1219)) ([9c30117](https://github.com/yschimke/rc-players/commit/9c301170a8fdf1480048faf5840e836ab427d501))
* invisible components take no press and change presence as AndroidX does ([#1247](https://github.com/yschimke/rc-players/issues/1247)) ([75c7a7c](https://github.com/yschimke/rc-players/commit/75c7a7c1eedd71836c783f7831fe1f8312d7aeb6))
* **player:** fill a pinning host with the root, as AndroidX does ([#1187](https://github.com/yschimke/rc-players/issues/1187)) ([c76252f](https://github.com/yschimke/rc-players/commit/c76252fd7e3da5054385580459225b57137fb893))
* **player:** hit-test a click before an offset at the un-offset frame ([#1188](https://github.com/yschimke/rc-players/issues/1188)) ([0762297](https://github.com/yschimke/rc-players/commit/0762297a79e4dc4535ca339c9a9b4cc3d669547c))
* **player:** hit-test press handlers at their wire position, as Compose UI does ([#1213](https://github.com/yschimke/rc-players/issues/1213)) ([235afb8](https://github.com/yschimke/rc-players/commit/235afb841b6bb6d1f527050c85a5f070fa78523d))
* **player:** lay out flows as measure version 5 does ([#1199](https://github.com/yschimke/rc-players/issues/1199)) ([843a751](https://github.com/yschimke/rc-players/commit/843a751f38b5ae27094113f2a738803bfa116ffa))
* **player:** paint unrooted components as AndroidX's paintingComponent does ([#1189](https://github.com/yschimke/rc-players/issues/1189)) ([6ad2a46](https://github.com/yschimke/rc-players/commit/6ad2a463df1a0e75e4a21a99c507ca282b8faa7f))
* **player:** play documents that reference resources they never define ([#1181](https://github.com/yschimke/rc-players/issues/1181)) ([2220c0b](https://github.com/yschimke/rc-players/commit/2220c0be6bb0e852d31e0eabee5b369f38e8715e))
* **player:** play invalid or undefined paths the way AndroidPaintContext does ([#1182](https://github.com/yschimke/rc-players/issues/1182)) ([8fc0eba](https://github.com/yschimke/rc-players/commit/8fc0ebab4487452e3642f1dc85310c8b3658b4e3))
* **player:** play layouts AndroidX accepts instead of refusing them ([#1179](https://github.com/yschimke/rc-players/issues/1179)) ([24c95e2](https://github.com/yschimke/rc-players/commit/24c95e2b59e1dcd6f8d1b5718c8e2d484cd6a6c6))
* **player:** play structures AndroidX tolerates instead of crashing ([#1183](https://github.com/yschimke/rc-players/issues/1183)) ([cc4937b](https://github.com/yschimke/rc-players/commit/cc4937bc3398d36b7627f540dd97642d918620ed))
* **player:** report the components inside a GONE one under inspection ([#1197](https://github.com/yschimke/rc-players/issues/1197)) ([3a14507](https://github.com/yschimke/rc-players/commit/3a14507bf150b9db6f9e94c49e2a48aab1582776))
* **player:** report the components inside an INVISIBLE one as INVISIBLE under inspection ([#1214](https://github.com/yschimke/rc-players/issues/1214)) ([3400b94](https://github.com/yschimke/rc-players/commit/3400b9431e20eb63aca336141a0a0bd5862ec858))
* **swift:** centre AppKit press regions on a coerced required size ([#1239](https://github.com/yschimke/rc-players/issues/1239)) ([6a7899b](https://github.com/yschimke/rc-players/commit/6a7899ba06988dfca886dad394f1e0af5f3e7e42))
* **swift:** decode paths, repeated ids, SKIP and 3x3 matrices as AndroidX does ([#1221](https://github.com/yschimke/rc-players/issues/1221)) ([b92e814](https://github.com/yschimke/rc-players/commit/b92e81449d71ea309c4602f7525c4b3e512e9cce))
* **swift:** hit-test AppKit press handlers at their wire position ([#1222](https://github.com/yschimke/rc-players/issues/1222)) ([35f770e](https://github.com/yschimke/rc-players/commit/35f770eb74b1ef7379172d1d9ef4519e769bd67d))
* **swift:** keep snapshot resolution off a deep stack ([#1233](https://github.com/yschimke/rc-players/issues/1233)) ([5b79d33](https://github.com/yschimke/rc-players/commit/5b79d33c7bbb99982b1ac3170545ed82dda0f38f))
* **swift:** lean-oracle density, bound positions and ancestor visibility on AppKit ([#1211](https://github.com/yschimke/rc-players/issues/1211)) ([a696afd](https://github.com/yschimke/rc-players/commit/a696afd5143a85802b795631069906e56a4fe0c8))
* **swift:** measure scrolls whose extents are named variables ([#1223](https://github.com/yschimke/rc-players/issues/1223)) ([9b06a24](https://github.com/yschimke/rc-players/commit/9b06a241d4687bcac02996ca185d9c2ce92bc343))
* **swift:** open the lean-oracle documents and publish component positions ([#1201](https://github.com/yschimke/rc-players/issues/1201)) ([ec3c581](https://github.com/yschimke/rc-players/commit/ec3c58158582740e31e161406da54e44170804c8))
* **swift:** place a component by the sum of its offsets ([#1226](https://github.com/yschimke/rc-players/issues/1226)) ([d47c758](https://github.com/yschimke/rc-players/commit/d47c758e8970c4ef6ee6a54eaffb5fda13b131e6))
* **swift:** report an exiting component visible and leave custom visibility progress in its arguments ([#1228](https://github.com/yschimke/rc-players/issues/1228)) ([d5df152](https://github.com/yschimke/rc-players/commit/d5df1522621d574e25e6ce60f83972dbe2eedc8c))
* **swift:** scale AppKit dp-typed text and published offsets with the capture density ([#1212](https://github.com/yschimke/rc-players/issues/1212)) ([79d651f](https://github.com/yschimke/rc-players/commit/79d651f7ad162b758c6e7d07de8b37a587346b0f))
* **swift:** scan unboxed path commands for variable dependencies ([#1224](https://github.com/yschimke/rc-players/issues/1224)) ([c18f241](https://github.com/yschimke/rc-players/commit/c18f24148c6741eb0304f012339e50ac51ffaf2b))

## [4.13.3](https://github.com/yschimke/rc-players/compare/v4.13.2...v4.13.3) (2026-12-14)


### Bug Fixes

* **compose:** stop a running bounds animation restarting on every measure ([#1165](https://github.com/yschimke/rc-players/issues/1165)) ([c049da4](https://github.com/yschimke/rc-players/commit/c049da4a7eedd7602d1a5ff365054502cfc74ff3))

## [4.13.2](https://github.com/yschimke/rc-players/compare/v4.13.1...v4.13.2) (2026-12-14)


### Bug Fixes

* **compose:** a shared text keeps its own size while a version morphs it ([#1159](https://github.com/yschimke/rc-players/issues/1159)) ([e903701](https://github.com/yschimke/rc-players/commit/e9037011a0bc07e9dacada4f53777ddb9a712d97))
* **compose:** a shared text keeps its whole line while a StateLayout switches ([#1161](https://github.com/yschimke/rc-players/issues/1161)) ([67b93a3](https://github.com/yschimke/rc-players/commit/67b93a355befc3c4536b279e2021ada65d60842f))
* **compose:** give each flattened text its own semantics node ([#1162](https://github.com/yschimke/rc-players/issues/1162)) ([d65fb0c](https://github.com/yschimke/rc-players/commit/d65fb0c2cfa62d6760264a89f62b619f3064672a))

## [4.13.1](https://github.com/yschimke/rc-players/compare/v4.13.0...v4.13.1) (2026-12-12)


### Bug Fixes

* **compose:** draw sans-serif in the host's default family when it has none ([#1157](https://github.com/yschimke/rc-players/issues/1157)) ([ddb9e58](https://github.com/yschimke/rc-players/commit/ddb9e58dcd99eb7c19c465db987545fdeef08e18))

## [4.13.0](https://github.com/yschimke/rc-players/compare/v4.12.0...v4.13.0) (2026-12-12)


### Features

* **wasm:** fetch a google: font family on demand ([#1155](https://github.com/yschimke/rc-players/issues/1155)) ([0a9c8c7](https://github.com/yschimke/rc-players/commit/0a9c8c7d72006ce748c452189a856b426bd86b90))


### Bug Fixes

* **compose:** draw dashed strokes from a paint's PATH_EFFECT ([#1153](https://github.com/yschimke/rc-players/issues/1153)) ([5f7a457](https://github.com/yschimke/rc-players/commit/5f7a45789a6dadcbf2892649886c517a39503e88))

## [4.12.0](https://github.com/yschimke/rc-players/compare/v4.11.0...v4.12.0) (2026-12-12)


### Features

* animate live document versions with RcVersionTransition ([#1148](https://github.com/yschimke/rc-players/issues/1148)) ([cd34ca0](https://github.com/yschimke/rc-players/commit/cd34ca0aba55bce849727f10f78f0df7b0af0a2a))


### Bug Fixes

* advance a StateLayout whose index is driven by the animation clock ([#1149](https://github.com/yschimke/rc-players/issues/1149)) ([0f8f771](https://github.com/yschimke/rc-players/commit/0f8f7719a457541146c95ca640806744157d6d92))
* **deps:** update dependency playwright to v1.66.0 ([#1145](https://github.com/yschimke/rc-players/issues/1145)) ([34f2796](https://github.com/yschimke/rc-players/commit/34f27968fb0702b782eb99efdc8f9a50d7e0ef89))
* **edit:** keep combineAsStates' second-branch bitmaps drawable ([#1150](https://github.com/yschimke/rc-players/issues/1150)) ([72c83b8](https://github.com/yschimke/rc-players/commit/72c83b86438a200e35227d050786198f0448a757))
* **wear-live:** count a window push of an update's change as pushed ([#1151](https://github.com/yschimke/rc-players/issues/1151)) ([3f2d7c3](https://github.com/yschimke/rc-players/commit/3f2d7c39f33b6f9bb0882c6da2910276902ccbb1))

## [4.11.0](https://github.com/yschimke/rc-players/compare/v4.10.0...v4.11.0) (2026-12-10)


### Features

* live Wear widget sessions (rc-widget-wear-live) ([#1137](https://github.com/yschimke/rc-players/issues/1137)) ([500b0fe](https://github.com/yschimke/rc-players/commit/500b0fe5ea7fdb08242e14f58474659a301114ef))
* **player:** let RcStreamPlayer take a hoisted RcStreamReceiver ([#1142](https://github.com/yschimke/rc-players/issues/1142)) ([bc57eee](https://github.com/yschimke/rc-players/commit/bc57eee74fb5c7b6a4f560f2777fabdc2534da41))


### Bug Fixes

* **bridge:** end players with End(error) when creator content, effects or action handlers throw ([#1138](https://github.com/yschimke/rc-players/issues/1138)) ([a61ee87](https://github.com/yschimke/rc-players/commit/a61ee871797b8a301a43b4d479feb022724472e4))
* **deps:** update androidx to v2.11.1 ([#1140](https://github.com/yschimke/rc-players/issues/1140)) ([9a59952](https://github.com/yschimke/rc-players/commit/9a5995239530e66bc54b272733bf983e24c82bed))
* unbreak the version catalog on main and deflake RcChatTest and a wasm Skia test ([#1141](https://github.com/yschimke/rc-players/issues/1141)) ([7a92bd5](https://github.com/yschimke/rc-players/commit/7a92bd5f261f86cad94c04ecd8639e8352587a3b))

## [4.10.0](https://github.com/yschimke/rc-players/compare/v4.9.0...v4.10.0) (2026-12-10)


### Features

* **rcrec:** slow motion slows the documents' own animations ([#1131](https://github.com/yschimke/rc-players/issues/1131)) ([97b6c14](https://github.com/yschimke/rc-players/commit/97b6c1450d374aac04da7a873f5dba618762443d))
* **rcrec:** tools to edit, annotate and render RC stream recordings ([#1129](https://github.com/yschimke/rc-players/issues/1129)) ([d873def](https://github.com/yschimke/rc-players/commit/d873def17754d159d9ac92caa8540c6ab470cf0a))


### Bug Fixes

* **deps:** update dependency canvas to v3.2.5 ([#1136](https://github.com/yschimke/rc-players/issues/1136)) ([79d5f8a](https://github.com/yschimke/rc-players/commit/79d5f8a98e880a827159b6aa98f0b6b6dba94f8d))
* **rcrec:** run the scene's frame clock at the recording's speeds too ([#1132](https://github.com/yschimke/rc-players/issues/1132)) ([4649333](https://github.com/yschimke/rc-players/commit/46493331274746739a0fb61a935193eb300810c5))

## [4.9.0](https://github.com/yschimke/rc-players/compare/v4.8.0...v4.9.0) (2026-12-09)


### Features

* **wasm:** play an RC stream from a WebSocket with ?stream= ([#1126](https://github.com/yschimke/rc-players/issues/1126)) ([7293199](https://github.com/yschimke/rc-players/commit/729319911e954914e621b07263cd2c5dc32b1965))

## [4.8.0](https://github.com/yschimke/rc-players/compare/v4.7.0...v4.8.0) (2026-12-09)


### Features

* **creation:** copy unchanged components' bytes instead of rendering them ([#1114](https://github.com/yschimke/rc-players/issues/1114)) ([13cd683](https://github.com/yschimke/rc-players/commit/13cd683495c2c50fbb70a255c440cf4b2250edb3))
* **creation:** share constants only within a keyed component ([#1110](https://github.com/yschimke/rc-players/issues/1110)) ([77f532c](https://github.com/yschimke/rc-players/commit/77f532cf21caf2a46839c7ea8aa54f3142a0a54d))
* **creation:** stream AI chat replies, with a finish that delivers the final version ([#1116](https://github.com/yschimke/rc-players/issues/1116)) ([14ff94f](https://github.com/yschimke/rc-players/commit/14ff94fa5f244c2db7a796b9e569fbb65729c1fb))
* **edit-stream:** derive changesets from what the creator saw change ([#1111](https://github.com/yschimke/rc-players/issues/1111)) ([f45873f](https://github.com/yschimke/rc-players/commit/f45873f8f10c820d3b5e33565e0e84911d999e97))
* **edit-stream:** keep edits across gaps and restarts, render per display, run action lambdas, and end streams for good ([#1115](https://github.com/yschimke/rc-players/issues/1115)) ([07efe46](https://github.com/yschimke/rc-players/commit/07efe46ffddcacdf566afc289005630bc79d91ef))
* **edit-stream:** record RC streams of several documents to a seekable file ([#1120](https://github.com/yschimke/rc-players/issues/1120)) ([42b6d8f](https://github.com/yschimke/rc-players/commit/42b6d8fe1f7acd3e1c4a5553005cb93d0b06641c))
* **edit-stream:** record what the person did beside a recording's documents ([#1124](https://github.com/yschimke/rc-players/issues/1124)) ([e035901](https://github.com/yschimke/rc-players/commit/e0359012a64eb6e58ab95f4dd72a3c35a59ca70e))
* **player:** carry RC streams over gRPC, Android's binder included ([#1117](https://github.com/yschimke/rc-players/issues/1117)) ([5c06592](https://github.com/yschimke/rc-players/commit/5c06592a29358b816af47d2657df7b512016bd7f))
* **stream:** RC streams, a session protocol with CMP creation and player ([#1088](https://github.com/yschimke/rc-players/issues/1088)) ([2b630a8](https://github.com/yschimke/rc-players/commit/2b630a848a6dd6cabcb6b310c46ba8bf588a1dad))


### Bug Fixes

* **build:** publish rc-player-edit-stream-grpc in release builds ([#1121](https://github.com/yschimke/rc-players/issues/1121)) ([d47210f](https://github.com/yschimke/rc-players/commit/d47210f0f5316e32bb656f74a11a1b502fb1bf44))
* **creation:** address review findings on RC streams ([#1122](https://github.com/yschimke/rc-players/issues/1122)) ([80c4699](https://github.com/yschimke/rc-players/commit/80c4699204abf83af02dbdcf389c32fa26e8f335))
* **deps:** update dependency canvas to v3.2.4 ([#1106](https://github.com/yschimke/rc-players/issues/1106)) ([0afdd6f](https://github.com/yschimke/rc-players/commit/0afdd6fd90870bbccfa941dc607890d85024d6df))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.30.3 ([#1107](https://github.com/yschimke/rc-players/issues/1107)) ([4ef219f](https://github.com/yschimke/rc-players/commit/4ef219f740cb41119a0f6aae3239d674e7108300))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.30.4 ([#1113](https://github.com/yschimke/rc-players/issues/1113)) ([3a24c84](https://github.com/yschimke/rc-players/commit/3a24c84d8aba7dfd997f02a2d01a832a82fdadb9))
* **deps:** update rust crate serde to v1.0.230 ([#1119](https://github.com/yschimke/rc-players/issues/1119)) ([92233b1](https://github.com/yschimke/rc-players/commit/92233b17c7ce1372ce18115c87e2546889a586b1))
* preserve original decode size for 1x1 external image placeholders ([#1105](https://github.com/yschimke/rc-players/issues/1105)) ([9c3b642](https://github.com/yschimke/rc-players/commit/9c3b642d1bcc837497b815b5d4dc0798eaf218d5))


### Performance Improvements

* bound Coil bitmap decode size to declared RcBitmapData dimensions ([#1103](https://github.com/yschimke/rc-players/issues/1103)) ([5327a32](https://github.com/yschimke/rc-players/commit/5327a3284e3aee1375e99e544cf974c8071fdaa5))

## [4.7.0](https://github.com/yschimke/rc-players/compare/v4.6.0...v4.7.0) (2026-12-07)


### Features

* **compose:** accept per-player draw execution limits ([#1072](https://github.com/yschimke/rc-players/issues/1072)) ([00cfff1](https://github.com/yschimke/rc-players/commit/00cfff16336c386a6b14bf714e4232d786ec1dd1))
* **edit-stream:** stream RC documents as edits with byte-exact replay ([#1074](https://github.com/yschimke/rc-players/issues/1074)) ([0af60c8](https://github.com/yschimke/rc-players/commit/0af60c8d9286dbec42588f8aa9ef1497d4a3d923))


### Bug Fixes

* **ci:** make the native UIKit package's Kotlin guard run without rg ([#1071](https://github.com/yschimke/rc-players/issues/1071)) ([2f6c076](https://github.com/yschimke/rc-players/commit/2f6c07695334bec2d067930581bb27722731986b))
* **compose:** handle nested same-axis scroll containers under unbounded constraints ([#1086](https://github.com/yschimke/rc-players/issues/1086)) ([968276e](https://github.com/yschimke/rc-players/commit/968276ed7a88c40d305022ca3d79ccec2167e3ff))
* **compose:** honor explicit stroke miter limits ([#1075](https://github.com/yschimke/rc-players/issues/1075)) ([ed8b264](https://github.com/yschimke/rc-players/commit/ed8b2649b5ce27997458bd4dc72beffbe554bc6e))
* **deps:** build the widget modules against Remote Compose alpha25 ([#1093](https://github.com/yschimke/rc-players/issues/1093)) ([8c0a368](https://github.com/yschimke/rc-players/commit/8c0a3689808267f27df1c819e4dd6f524d609e76))
* **deps:** move rc-player-rune's Rune patches to the same revision as rune ([#1079](https://github.com/yschimke/rc-players/issues/1079)) ([a226d97](https://github.com/yschimke/rc-players/commit/a226d970f67457836007602bddcd0de5857952e5))
* **deps:** re-sync the creation fork to Remote Compose alpha25 ([#1096](https://github.com/yschimke/rc-players/issues/1096)) ([e287e26](https://github.com/yschimke/rc-players/commit/e287e26fb814744bef298b918d7195318e8afce6))
* **deps:** update rune digest to 0e096b5 ([#1081](https://github.com/yschimke/rc-players/issues/1081)) ([c3bfed1](https://github.com/yschimke/rc-players/commit/c3bfed198353bd3a4280b24bafe3db33ca2c7e5d))
* **deps:** update rune digest to 1542468 ([#1087](https://github.com/yschimke/rc-players/issues/1087)) ([571f29b](https://github.com/yschimke/rc-players/commit/571f29bfcb30845770791deb5056e618f4c9af98))
* **deps:** update rune digest to 2bf132a ([#1063](https://github.com/yschimke/rc-players/issues/1063)) ([92a7cb8](https://github.com/yschimke/rc-players/commit/92a7cb8a76cd95a2831f16a61137aab4440366a5))
* **deps:** update rune digest to 587a9e3 ([#1089](https://github.com/yschimke/rc-players/issues/1089)) ([a1fde11](https://github.com/yschimke/rc-players/commit/a1fde116b67c4fb2385cf78f9601955de50bbb68))
* **deps:** update rune digest to 86c9e3d ([#1090](https://github.com/yschimke/rc-players/issues/1090)) ([a4d479c](https://github.com/yschimke/rc-players/commit/a4d479ccd85843ccd8cc0d68319564bb48d75733))
* **deps:** update rune digest to 8a154c0 ([#1080](https://github.com/yschimke/rc-players/issues/1080)) ([0a4b878](https://github.com/yschimke/rc-players/commit/0a4b878899602283442b02ea638fe2d33c4516f5))
* **deps:** update rune digest to a047e57 ([#1067](https://github.com/yschimke/rc-players/issues/1067)) ([e0b6238](https://github.com/yschimke/rc-players/commit/e0b62382085677e663a7ef4d4ce3a0b3cc1e10c2))
* **deps:** update rune digest to a498c07 ([#1076](https://github.com/yschimke/rc-players/issues/1076)) ([b72ff1b](https://github.com/yschimke/rc-players/commit/b72ff1b49b1041f67e4d937b466696feb696d1f0))
* **deps:** update rune digest to a6a4541 ([#1082](https://github.com/yschimke/rc-players/issues/1082)) ([ef4702e](https://github.com/yschimke/rc-players/commit/ef4702ef73a900cbf30224e4ab43b0be1e9517cd))
* **deps:** update rune digest to ac29a92 ([#1065](https://github.com/yschimke/rc-players/issues/1065)) ([3838960](https://github.com/yschimke/rc-players/commit/383896025e96618155d3043192b5695cec400368))
* **deps:** update rune to 5b1deb9 ([#1094](https://github.com/yschimke/rc-players/issues/1094)) ([e5e4ab6](https://github.com/yschimke/rc-players/commit/e5e4ab6faa1240a1d05a3c40c8420f55e450dfa1))
* **deps:** update rune to 7a7976a ([#1095](https://github.com/yschimke/rc-players/issues/1095)) ([ada4735](https://github.com/yschimke/rc-players/commit/ada473587e708c7a64f00a8a9b533a4772f252a9))
* **deps:** update rune to 86c9e3d ([#1092](https://github.com/yschimke/rc-players/issues/1092)) ([412fbfb](https://github.com/yschimke/rc-players/commit/412fbfb98f57b98a7ae1b8e2c3a5b2fb59fdfb56))
* **deps:** update rune to dd91cc3 ([#1097](https://github.com/yschimke/rc-players/issues/1097)) ([db029fa](https://github.com/yschimke/rc-players/commit/db029fac0833449b96252744b1ba9d8832a69383))
* **deps:** update rust crate gpui to v0.3.16 ([#1083](https://github.com/yschimke/rc-players/issues/1083)) ([87da079](https://github.com/yschimke/rc-players/commit/87da07933d81406567ea5fea79056f332d660243))
* **deps:** update rust crate gpui_platform to v0.3.16 ([#1084](https://github.com/yschimke/rc-players/issues/1084)) ([2eab288](https://github.com/yschimke/rc-players/commit/2eab28862fbc47fd472f34a20c0d10c54e898738))
* **deps:** update rust crate serde_json to v1.0.156 ([#1077](https://github.com/yschimke/rc-players/issues/1077)) ([6586820](https://github.com/yschimke/rc-players/commit/658682083e713b61a4ddfd3dbbb5f7eb5c602180))
* **deps:** update rust crate serde_json to v1.0.157 ([#1085](https://github.com/yschimke/rc-players/issues/1085)) ([c9d2fe5](https://github.com/yschimke/rc-players/commit/c9d2fe548ab2b856ab09d24865b4b95d436634dc))
* **rune:** read full operands of PathData segments ([#1098](https://github.com/yschimke/rc-players/issues/1098)) ([2929b53](https://github.com/yschimke/rc-players/commit/2929b53fe15e5fbc65be5a94eb4f6a60563bdd8c))
* **swift:** clamp AppKit clip radii to the current bounds ([#1078](https://github.com/yschimke/rc-players/issues/1078)) ([b7e60ad](https://github.com/yschimke/rc-players/commit/b7e60ad97f40444364e90f886bef8dd023f1b604))
* **swift:** clip drawing for empty intersecting paths ([#1070](https://github.com/yschimke/rc-players/issues/1070)) ([4e4486e](https://github.com/yschimke/rc-players/commit/4e4486e30eac9f3b8e441c3039db997a80e8a2e3))
* **swift:** honor ImageLayout crop in AppKit ([#1069](https://github.com/yschimke/rc-players/issues/1069)) ([5b38b85](https://github.com/yschimke/rc-players/commit/5b38b851e27d449728ea8a8fe7a5ab9bacd18ccf))

## [4.6.0](https://github.com/yschimke/rc-players/compare/v4.5.2...v4.6.0) (2026-12-06)


### Features

* **rune:** add Rune-native Remote Compose player and share core runtime state ([#1056](https://github.com/yschimke/rc-players/issues/1056)) ([1f18315](https://github.com/yschimke/rc-players/commit/1f18315b6aba5db1a1949b485b27c78775091fa9))


### Bug Fixes

* **compose:** bound operations per outermost draw ([#1059](https://github.com/yschimke/rc-players/issues/1059)) ([dffc7c6](https://github.com/yschimke/rc-players/commit/dffc7c6d59d302d207fe2dc60c336446364d174d))
* **compose:** cap remote sizes before Compose Constraints ([#1035](https://github.com/yschimke/rc-players/issues/1035)) ([d4dba09](https://github.com/yschimke/rc-players/commit/d4dba09b8e5685d9860ed5943335fd520e0a2b08))
* **deps:** pin rust crate image to =0.25.10 ([#1057](https://github.com/yschimke/rc-players/issues/1057)) ([1aa1cc5](https://github.com/yschimke/rc-players/commit/1aa1cc589d66efb13e135ce7dd374278b2905637))
* **deps:** update rune digest to 2fb3f3e ([#1061](https://github.com/yschimke/rc-players/issues/1061)) ([b64c5db](https://github.com/yschimke/rc-players/commit/b64c5db7cd745d999e0e516557047343c551b85f))
* **deps:** update rune digest to 6787ae4 ([#1058](https://github.com/yschimke/rc-players/issues/1058)) ([84619b3](https://github.com/yschimke/rc-players/commit/84619b3b9d62c431561edf303ed969da9a57dbbd))
* **deps:** update rune digest to 9e142df ([#1062](https://github.com/yschimke/rc-players/issues/1062)) ([399071e](https://github.com/yschimke/rc-players/commit/399071e719de6bc7875c6c3b687382fefc588605))
* **players:** preserve named float override ownership ([#1060](https://github.com/yschimke/rc-players/issues/1060)) ([c653274](https://github.com/yschimke/rc-players/commit/c653274409e68aa1355880f6e40063b3fc61b549))
* **runtime:** accept non-finite float-array elements and keep signed-zero float semantics ([#1040](https://github.com/yschimke/rc-players/issues/1040)) ([fa27acc](https://github.com/yschimke/rc-players/commit/fa27acce663375260cdfa46dcc6a1621c7c0ff34))

## [4.5.2](https://github.com/yschimke/rc-players/compare/v4.5.1...v4.5.2) (2026-12-04)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.30.2 ([#1048](https://github.com/yschimke/rc-players/issues/1048)) ([f3c6ec3](https://github.com/yschimke/rc-players/commit/f3c6ec3af17f006f88d55603d30a2e7ac30f094a))
* **ts-player:** scale literal text sizes by density in DP documents ([#1051](https://github.com/yschimke/rc-players/issues/1051)) ([d1a56d7](https://github.com/yschimke/rc-players/commit/d1a56d7ca080bd24ed23cafcdbac2bbac1d74ed4))

## [4.5.1](https://github.com/yschimke/rc-players/compare/v4.5.0...v4.5.1) (2026-12-03)


### Bug Fixes

* **deps:** update dependency androidx.annotation:annotation to v1.11.0 ([#1047](https://github.com/yschimke/rc-players/issues/1047)) ([34db1dd](https://github.com/yschimke/rc-players/commit/34db1dd38c636fba35ff6021adbff76c17f6187c))
* **deps:** update kotlin to v2.5.0 ([#1044](https://github.com/yschimke/rc-players/issues/1044)) ([a9a27b2](https://github.com/yschimke/rc-players/commit/a9a27b2aceb84e2ef8752f89860037809cf2c54a))
* **native-uikit:** a clipped multi-line UILabel wraps its last line, as AndroidX does ([#1043](https://github.com/yschimke/rc-players/issues/1043)) ([9834620](https://github.com/yschimke/rc-players/commit/983462097980474bfb93f694afb58ad4811ddf50))
* **native-uikit:** count a host string once per frame against the text budget ([#1036](https://github.com/yschimke/rc-players/issues/1036)) ([d69b728](https://github.com/yschimke/rc-players/commit/d69b728bfe8c0834f69dbe02acfac47a40e43e84))
* **native-uikit:** place a bitmap in whole pixels without trapping, as ImageScaling does ([#1038](https://github.com/yschimke/rc-players/issues/1038)) ([1b5f03e](https://github.com/yschimke/rc-players/commit/1b5f03e5f3c2dbc5a0734b946d0619666dbe5f09))
* **players:** a marquee with a negative velocity sweeps as AndroidX's does ([#1033](https://github.com/yschimke/rc-players/issues/1033)) ([9ee6e52](https://github.com/yschimke/rc-players/commit/9ee6e522a8b07f3f3c1866eab2009d71be6a2673))
* **players:** align a text by the low 16 bits of its alignment word, as CoreText does ([#1030](https://github.com/yschimke/rc-players/issues/1030)) ([d63d1bf](https://github.com/yschimke/rc-players/commit/d63d1bfedb5024ddc97392ff8aef6d0b87fe4f77))
* **players:** round, fract, min and max as Java's Math does ([#1028](https://github.com/yschimke/rc-players/issues/1028)) ([e1a7aca](https://github.com/yschimke/rc-players/commit/e1a7acafb28b41a441bfa85e7a8cd2f03638ed97))
* **players:** take a text size and weight as Android's Paint does ([#1034](https://github.com/yschimke/rc-players/issues/1034)) ([e1989ab](https://github.com/yschimke/rc-players/commit/e1989ab79696118a0854e8dbc45a2f5a41670a9c))
* **runtime:** a spring whose target is not finite stops repainting ([#1037](https://github.com/yschimke/rc-players/issues/1037)) ([46c73b7](https://github.com/yschimke/rc-players/commit/46c73b7e65e6deae12c7d72d96bd112096487533))

## [4.5.0](https://github.com/yschimke/rc-players/compare/v4.4.1...v4.5.0) (2026-12-01)


### Features

* **gpui:** add rc-gpui-render headless PNG CLI and worker protocol ([#1029](https://github.com/yschimke/rc-players/issues/1029)) ([b455882](https://github.com/yschimke/rc-players/commit/b45588250ee579ea3ae3e15b35aacd084cbcebbf))


### Bug Fixes

* **gpui:** preserve color overrides during eval ops and avoid double font scaling ([#1032](https://github.com/yschimke/rc-players/issues/1032)) ([09d4eb9](https://github.com/yschimke/rc-players/commit/09d4eb9f7270d59f22a21f44963fa630530ffe9c))

## [4.4.1](https://github.com/yschimke/rc-players/compare/v4.4.0...v4.4.1) (2026-12-01)


### Bug Fixes

* **deps:** update dependency playwright to v1.65.2 ([#1026](https://github.com/yschimke/rc-players/issues/1026)) ([c103ae3](https://github.com/yschimke/rc-players/commit/c103ae35fac3c28f62dc46ec9fc28cf744d97047))
* **deps:** update rust crate base64 to v0.23.1 ([#1025](https://github.com/yschimke/rc-players/issues/1025)) ([b3b6a8b](https://github.com/yschimke/rc-players/commit/b3b6a8bcc0b38fab3ca4ff6a7d359bc59ed94b8d))

## [4.4.0](https://github.com/yschimke/rc-players/compare/v4.3.1...v4.4.0) (2026-12-01)


### Features

* **gpui:** split into publishable Rust workspace and add crates.io publishing ([#1020](https://github.com/yschimke/rc-players/issues/1020)) ([5d5e41e](https://github.com/yschimke/rc-players/commit/5d5e41e6ee130bd970b63ab15150c4c7528a1f29))


### Bug Fixes

* **deps:** pin dependencies ([#1024](https://github.com/yschimke/rc-players/issues/1024)) ([32ce696](https://github.com/yschimke/rc-players/commit/32ce6961aa6f0ed0c3b7b1546defebbda37498c8))

## [4.3.1](https://github.com/yschimke/rc-players/compare/v4.3.0...v4.3.1) (2026-12-01)


### Bug Fixes

* **deps:** pin dependencies ([#1016](https://github.com/yschimke/rc-players/issues/1016)) ([24b1df1](https://github.com/yschimke/rc-players/commit/24b1df1703d3e6e83b9e7811b5a96b9ebf8f63d2))
* **deps:** update compose-preview-contracts to 3.48.0 and compose-preview-daemon to 3.30.0 ([#1022](https://github.com/yschimke/rc-players/issues/1022)) ([0253928](https://github.com/yschimke/rc-players/commit/0253928f071c0a915a8925dd51a64cc188f3afac))
* **deps:** update rust crate base64 to 0.23 ([#1018](https://github.com/yschimke/rc-players/issues/1018)) ([c782e7f](https://github.com/yschimke/rc-players/commit/c782e7f791c1973ab1ce34b73e484b72643ccaf5))

## [4.3.0](https://github.com/yschimke/rc-players/compare/v4.2.1...v4.3.0) (2026-12-01)


### Features

* **prototype:** add GPUI-native Remote Compose player prototype ([#1015](https://github.com/yschimke/rc-players/issues/1015)) ([e618559](https://github.com/yschimke/rc-players/commit/e618559b3f853469d8279ad98c31014bc8955643))
* **swift:** draw DrawTextOnCircle on the native UIKit and AppKit players ([#1012](https://github.com/yschimke/rc-players/issues/1012)) ([f85e148](https://github.com/yschimke/rc-players/commit/f85e1489cee024395a891fb1cfe9fff644f67754))
* **swift:** publish scroll maximumOffset and contentLength from layout ([#1008](https://github.com/yschimke/rc-players/issues/1008)) ([0594fc4](https://github.com/yschimke/rc-players/commit/0594fc462f15f88825e7303084a48e13fcd1ab94))
* **swift:** settle a paged scroll on its page as AndroidX's touch expression does ([#1013](https://github.com/yschimke/rc-players/issues/1013)) ([708a22f](https://github.com/yschimke/rc-players/commit/708a22f59a885586655fae0faf784399ed8c91c7))


### Bug Fixes

* **deps:** update ktfmt to v0.29.0 ([#1005](https://github.com/yschimke/rc-players/issues/1005)) ([b1deec8](https://github.com/yschimke/rc-players/commit/b1deec84bc8652e4831dacfee65e3d3d1936d1be))
* **swift:** compare host values as Kotlin does, checked by a Kotlin-to-Swift named-value differential ([#1014](https://github.com/yschimke/rc-players/issues/1014)) ([5582b42](https://github.com/yschimke/rc-players/commit/5582b427205d1a22cf84516c8b0a5e7cf11f89c1))
* **swift:** resolve every document in one wire-ordered pass, as the Kotlin player does ([#1011](https://github.com/yschimke/rc-players/issues/1011)) ([8105b86](https://github.com/yschimke/rc-players/commit/8105b86709904621e9af795df340f6a65eb32b95))


### Performance Improvements

* update scroll extents per value instead of re-evaluating the document ([#1010](https://github.com/yschimke/rc-players/issues/1010)) ([16c2f93](https://github.com/yschimke/rc-players/commit/16c2f934679615024b03acaa25931a226c36e580))

## [4.2.1](https://github.com/yschimke/rc-players/compare/v4.2.0...v4.2.1) (2026-11-28)


### Bug Fixes

* **swift:** use layoutNode.heightType and split rc-swift mirror sync job ([#1003](https://github.com/yschimke/rc-players/issues/1003)) ([36d810f](https://github.com/yschimke/rc-players/commit/36d810f568e73b8a638a167c324996730f48c673))

## [4.2.0](https://github.com/yschimke/rc-players/compare/v4.1.0...v4.2.0) (2026-11-28)


### Features

* add pure-Swift rc-swift mirror distribution ([#1001](https://github.com/yschimke/rc-players/issues/1001)) ([3e29de7](https://github.com/yschimke/rc-players/commit/3e29de7c79b606d6e23625dd0403289f1d8826e3))
* **codegen:** re-sync remote-generator to androidx-main eea2499, converging on upstream's Swift generator ([#998](https://github.com/yschimke/rc-players/issues/998)) ([8684d9e](https://github.com/yschimke/rc-players/commit/8684d9e175160c59b2fb144713624d0728b207af))
* **swift:** add wrap-content sizing and Apple font compatibility mode ([#1002](https://github.com/yschimke/rc-players/issues/1002)) ([adcaa10](https://github.com/yschimke/rc-players/commit/adcaa10ad191b74e000edd6d40ac38eda0b12db6))
* **swift:** RemoteScrollView with scroll position and paging, and a RemoteList that scrolls ([#996](https://github.com/yschimke/rc-players/issues/996)) ([64f14fc](https://github.com/yschimke/rc-players/commit/64f14fcbaaddface7bf2aaf0c4eb018f48e9d16e))


### Bug Fixes

* **deps:** update dependency androidx.annotation:annotation to v1.11.0 ([#1000](https://github.com/yschimke/rc-players/issues/1000)) ([28f008e](https://github.com/yschimke/rc-players/commit/28f008e85868cdfb757bb4dea883f340ce0b8f77))

## [4.1.0](https://github.com/yschimke/rc-players/compare/v4.0.0...v4.1.0) (2026-11-27)


### Features

* **swift:** Apple component libraries on RcCreation ([#991](https://github.com/yschimke/rc-players/issues/991)) ([05ad243](https://github.com/yschimke/rc-players/commit/05ad243e6c481f87d0f32009db9e1b1b8c878934))
* **swift:** floats as integers on the native player and in RcCreation ([#992](https://github.com/yschimke/rc-players/issues/992)) ([6942447](https://github.com/yschimke/rc-players/commit/6942447a690a2bef607c1f4c8cf533c14700d879))
* **swift:** hierarchical .secondary foreground style ([#995](https://github.com/yschimke/rc-players/issues/995)) ([629d63a](https://github.com/yschimke/rc-players/commit/629d63a969b297165f6e2930e7578ca601a7da09))
* **swift:** RcCreation state layouts as switch/if, environment text styles, RemoteForEach, draw-behind backgrounds ([#990](https://github.com/yschimke/rc-players/issues/990)) ([bfd4b3c](https://github.com/yschimke/rc-players/commit/bfd4b3cac9762aa8f219dd456167e58e82af742e))
* **swift:** typed host writes for RcCreation variables ([#993](https://github.com/yschimke/rc-players/issues/993)) ([63f3639](https://github.com/yschimke/rc-players/commit/63f36390893b7199ab1a750603bc41eabcc2d698))


### Bug Fixes

* **deps:** update dependency androidx.annotation:annotation to v1.11.0 ([#986](https://github.com/yschimke/rc-players/issues/986)) ([66f883c](https://github.com/yschimke/rc-players/commit/66f883cd0d3779b270e7a6d45500ddc2915faca4))
* **deps:** update dependency com.squareup:kotlinpoet to v2.4.0 ([#987](https://github.com/yschimke/rc-players/issues/987)) ([01b3a83](https://github.com/yschimke/rc-players/commit/01b3a838a75d52af9afecfcc3cd667e1bf22c34a))
* **deps:** update dependency org.jspecify:jspecify to v1.0.1 ([#985](https://github.com/yschimke/rc-players/issues/985)) ([31e5325](https://github.com/yschimke/rc-players/commit/31e53255017f00cabd9b8c146197bc546ba91425))
* **swift:** RcCreation and wire-binding bugs from the second [#984](https://github.com/yschimke/rc-players/issues/984) review ([#989](https://github.com/yschimke/rc-players/issues/989)) ([df47021](https://github.com/yschimke/rc-players/commit/df4702167aaa3152a90358df9e43f8ef6e221b64))
* **swift:** write an interpolated RemoteInt as its digits ([#997](https://github.com/yschimke/rc-players/issues/997)) ([3ce584d](https://github.com/yschimke/rc-players/commit/3ce584d6170b47d1b642eb65b112853095c6ca42))

## [4.0.0](https://github.com/yschimke/rc-players/compare/v3.12.1...v4.0.0) (2026-11-27)


### ⚠ BREAKING CHANGES

* **wasm:** read namedValues colours as the web player does ([#967](https://github.com/yschimke/rc-players/issues/967))

### Features

* **ios:** clear host values and set long and float-array values on the Swift players ([#983](https://github.com/yschimke/rc-players/issues/983)) ([94b1a25](https://github.com/yschimke/rc-players/commit/94b1a254e1d8625407983f9afcc3b33b25e66020))
* **runtime:** one host value type and one value-to-type rule for every Kotlin host ([#957](https://github.com/yschimke/rc-players/issues/957)) ([5883f68](https://github.com/yschimke/rc-players/commit/5883f68c17de82d29b3d20813a8e15502c6767f1))
* **swift:** add RcCreation, a SwiftUI-style Swift API, on Swift 6 bindings from a forked AndroidX remote-generator ([#984](https://github.com/yschimke/rc-players/issues/984)) ([644758a](https://github.com/yschimke/rc-players/commit/644758ae31d20fe9dd0ffa2f0ce3b19c05dea13b))


### Bug Fixes

* **apple-ui:** stop the Swift controls sample losing edits and stabilize the iOS UI tests ([#981](https://github.com/yschimke/rc-players/issues/981)) ([ce3b186](https://github.com/yschimke/rc-players/commit/ce3b186abbb8ed82ea386fd3aa94e6fde19538b6))
* **compose:** clear ModulateAlpha layer across player-inserted child layers ([#973](https://github.com/yschimke/rc-players/issues/973)) ([9675e69](https://github.com/yschimke/rc-players/commit/9675e693b9772105650d772dcfc08b147a3fbe2d))
* **compose:** fade an offset child of a ModulateAlpha layer on Skiko ([#968](https://github.com/yschimke/rc-players/issues/968)) ([dba632e](https://github.com/yschimke/rc-players/commit/dba632e9c32aaa0859cfc0a78416f3a9cce18545))
* **compose:** keep a node's subtree when its ModulateAlpha layer changes ([#970](https://github.com/yschimke/rc-players/issues/970)) ([8151a98](https://github.com/yschimke/rc-players/commit/8151a98193cc6be8f925f7ff26dfcf824fb37f77))
* **compose:** start an embedded document with no ModulateAlpha layer ([#971](https://github.com/yschimke/rc-players/issues/971)) ([a72bf77](https://github.com/yschimke/rc-players/commit/a72bf778b0d705b920606cc999111e4e86f08410))
* **deps:** update dependency com.android.tools.build:gradle to v9.5.3 ([#965](https://github.com/yschimke/rc-players/issues/965)) ([157853d](https://github.com/yschimke/rc-players/commit/157853d4825a641b73dce092e17b284a850be896))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.47.0 ([#961](https://github.com/yschimke/rc-players/issues/961)) ([70c2367](https://github.com/yschimke/rc-players/commit/70c236781705da7225530cd23087ecbc4eac71c9))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.29.1 ([#960](https://github.com/yschimke/rc-players/issues/960)) ([fbe8804](https://github.com/yschimke/rc-players/commit/fbe880472f36c82470e1469963afa89f192fd262))
* **deps:** update ktor to v3.6.2 ([#966](https://github.com/yschimke/rc-players/issues/966)) ([02718cb](https://github.com/yschimke/rc-players/commit/02718cb7a4cc8576150c25bb03b54bb1cdd287ea))
* **edit,launcher:** bake host-density layout spacing for AndroidX View and Wear players ([#976](https://github.com/yschimke/rc-players/issues/976)) ([9bf6e17](https://github.com/yschimke/rc-players/commit/9bf6e1729615774e536891aca81e4338009ccf4f))
* **ios:** a controller write that returned true is shown, also across native session reopens ([#969](https://github.com/yschimke/rc-players/issues/969)) ([39023da](https://github.com/yschimke/rc-players/commit/39023dadbb922a39f12e60270351b7b5a898db6d))
* **ios:** clear stale float overrides on int writes and update native fallback in place ([#974](https://github.com/yschimke/rc-players/issues/974)) ([3ed81da](https://github.com/yschimke/rc-players/commit/3ed81da5a345910c5720ee812c6bcb994f5b621f))
* **swift:** native session follows Kotlin on numeric and colour writes ([#980](https://github.com/yschimke/rc-players/issues/980)) ([6b033df](https://github.com/yschimke/rc-players/commit/6b033dfeda5d327e0e20e9721318c8f29340f3b6))
* **wasm:** drop a bad namedValues element on its own, not the whole array ([#975](https://github.com/yschimke/rc-players/issues/975)) ([175469a](https://github.com/yschimke/rc-players/commit/175469a65559de871432d0740d2c4abbc794f686))
* **wasm:** read namedValues colours as the web player does ([#967](https://github.com/yschimke/rc-players/issues/967)) ([0df491b](https://github.com/yschimke/rc-players/commit/0df491b0277a6a15af272eeccf65df4e30b12d17))

## [3.12.1](https://github.com/yschimke/rc-players/compare/v3.12.0...v3.12.1) (2026-11-23)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.46.0 ([#954](https://github.com/yschimke/rc-players/issues/954)) ([df33e3a](https://github.com/yschimke/rc-players/commit/df33e3a36d25080cd0662f6a4549d80314ff5605))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.28.2 ([#948](https://github.com/yschimke/rc-players/issues/948)) ([606e3ca](https://github.com/yschimke/rc-players/commit/606e3ca7e05e2f11a6319de1125cdc3f3b35ea53))
* read a missing text as empty and draw no path for an empty path expression ([#955](https://github.com/yschimke/rc-players/issues/955)) ([fede7b9](https://github.com/yschimke/rc-players/commit/fede7b9a0d9415613321be59c4646ec39cb4d2cd))

## [3.12.0](https://github.com/yschimke/rc-players/compare/v3.11.0...v3.12.0) (2026-11-21)


### Features

* fire a touch expression's touch-effect haptic as its value crosses a stop ([#951](https://github.com/yschimke/rc-players/issues/951)) ([bb43376](https://github.com/yschimke/rc-players/commit/bb43376ad84b5f1db50be22691e37d571ca9a17c))

## [3.11.0](https://github.com/yschimke/rc-players/compare/v3.10.0...v3.11.0) (2026-11-21)


### Features

* **ios:** set integer and boolean variables from the Swift controller ([#949](https://github.com/yschimke/rc-players/issues/949)) ([78dd947](https://github.com/yschimke/rc-players/commit/78dd94767104afe4bede4bd679bb34a5d5198148))

## [3.10.0](https://github.com/yschimke/rc-players/compare/v3.9.0...v3.10.0) (2026-11-21)


### Features

* **player:** add opt-in embedded documents support and feed benchmark ([#937](https://github.com/yschimke/rc-players/issues/937)) ([369b342](https://github.com/yschimke/rc-players/commit/369b342b749de2e43656c4546d61a47419687f09))


### Bug Fixes

* **deps:** update dependency com.android.tools.build:gradle to v9.5.2 ([#946](https://github.com/yschimke/rc-players/issues/946)) ([ccacc3d](https://github.com/yschimke/rc-players/commit/ccacc3db7c23474cbd165a557aba22c52db45e6f))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.45.0 ([#947](https://github.com/yschimke/rc-players/issues/947)) ([58b1000](https://github.com/yschimke/rc-players/commit/58b100029c8712eb8fd6c36c7951a668f780007b))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.28.1 ([#935](https://github.com/yschimke/rc-players/issues/935)) ([432ede0](https://github.com/yschimke/rc-players/commit/432ede0ac968e5ae1c970cb0a90d33c1cdc6aa2f))
* **swift:** port CMP fontStyle, 255-color gradient, compositingStrategy, and NaN fallback fixes ([#939](https://github.com/yschimke/rc-players/issues/939)) ([a8ac3ba](https://github.com/yschimke/rc-players/commit/a8ac3ba7e20c08e736dab0d6633536ca45bbc833))


### Performance Improvements

* **player:** optimize embedded documents runtime and add static inlining ([#943](https://github.com/yschimke/rc-players/issues/943)) ([d06119b](https://github.com/yschimke/rc-players/commit/d06119b3db95271f297555e68f84ab0456290fdb))
* **swift:** add NativeSwiftPreparedDocument cache, fix static wall-clock cache, and skip intermediate input builds ([#940](https://github.com/yschimke/rc-players/issues/940)) ([15a84c6](https://github.com/yschimke/rc-players/commit/15a84c670350fd47f857e9b316d8a537d23eeefc))
* **swift:** expand core, mobile iOS, and desktop macOS benchmarks ([#938](https://github.com/yschimke/rc-players/issues/938)) ([46af4cb](https://github.com/yschimke/rc-players/commit/46af4cbd99e8bc2f4014945880a679c2bdee491b))
* **swift:** fix quadratic UIKit update, guard TextLabel/ImageView/AppKit canvas redraws, cache local font lookup, and optimize sweep gradients ([#941](https://github.com/yschimke/rc-players/issues/941)) ([20e60af](https://github.com/yschimke/rc-players/commit/20e60af4579888ab3ac71c01a117743e16116fe5))

## [3.9.0](https://github.com/yschimke/rc-players/compare/v3.8.0...v3.9.0) (2026-11-19)


### Features

* **third-party:** refresh the vendored Remote Compose code to the alpha24 cut ([#931](https://github.com/yschimke/rc-players/issues/931)) ([8e37308](https://github.com/yschimke/rc-players/commit/8e373082e43a320c01120aac5880741bd3cd0f2c))


### Bug Fixes

* **deps:** update androidx-compose ([#932](https://github.com/yschimke/rc-players/issues/932)) ([7259bfc](https://github.com/yschimke/rc-players/commit/7259bfc07995a41de709425c287d461918029e5b))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.44.0 ([#929](https://github.com/yschimke/rc-players/issues/929)) ([703ded9](https://github.com/yschimke/rc-players/commit/703ded907eb41609c64c3a7768fb98227cc21ab6))
* **deps:** update dependency org.robolectric:robolectric to v4.18 ([#886](https://github.com/yschimke/rc-players/issues/886)) ([155f9cf](https://github.com/yschimke/rc-players/commit/155f9cfb723f7bef9329814fd4c79165ff01b7b2))
* **deps:** update Remote Compose to 1.0.0-alpha24 ([#933](https://github.com/yschimke/rc-players/issues/933)) ([a59a9cf](https://github.com/yschimke/rc-players/commit/a59a9cf00ce375038bc968c05b2874f648514bd5))

## [3.8.0](https://github.com/yschimke/rc-players/compare/v3.7.0...v3.8.0) (2026-11-16)


### Features

* **edit:** hardcodeComponentSizes, and Wear widgets made for their container's size ([#923](https://github.com/yschimke/rc-players/issues/923)) ([f36dbc4](https://github.com/yschimke/rc-players/commit/f36dbc4c30881f9719e0ac7e3d5b798c499d7e63))
* **rc-widget:** RcWearHost.Previews, the hosts Glance Wear's previews draw a widget in ([#922](https://github.com/yschimke/rc-players/issues/922)) ([17a80b4](https://github.com/yschimke/rc-players/commit/17a80b487a927e6c770b3822d7f431ad32c66947))


### Bug Fixes

* **edit:** component sizes follow the player for state layouts, visibility and exact sizes ([#925](https://github.com/yschimke/rc-players/issues/925)) ([55c473a](https://github.com/yschimke/rc-players/commit/55c473ae55bae362a73b4f5dafc8eb3ba6529beb))

## [3.7.0](https://github.com/yschimke/rc-players/compare/v3.6.1...v3.7.0) (2026-11-16)


### Features

* **creation:** Wear Remote Material 3 for Compose Multiplatform (rc-creation-wear-material3) ([#920](https://github.com/yschimke/rc-players/issues/920)) ([51371e9](https://github.com/yschimke/rc-players/commit/51371e969afdf827d60dc040a36cee2d2614ff4f))

## [3.6.1](https://github.com/yschimke/rc-players/compare/v3.6.0...v3.6.1) (2026-11-16)


### Bug Fixes

* **rc-player:** a host value change composes the player once, on the frame it lands ([#919](https://github.com/yschimke/rc-players/issues/919)) ([9023ba9](https://github.com/yschimke/rc-players/commit/9023ba9b000bb426af7d25a96afbb459a71c371f))
* **rc-widget:** size breakpoints read the component's size unnamed ([#917](https://github.com/yschimke/rc-players/issues/917)) ([02eaab8](https://github.com/yschimke/rc-players/commit/02eaab840c6c83ca0f5e1d892bf75df60df3839b))

## [3.6.0](https://github.com/yschimke/rc-players/compare/v3.5.3...v3.6.0) (2026-11-15)


### Features

* **edit:** structural text and diff for .rc documents, and a capture determinism test ([#913](https://github.com/yschimke/rc-players/issues/913)) ([7785be8](https://github.com/yschimke/rc-players/commit/7785be831ec179ddfac7700fc128161028c905eb))


### Performance Improvements

* **rc-player:** a host value change recomposes, measures and draws only what read it ([#915](https://github.com/yschimke/rc-players/issues/915)) ([580035b](https://github.com/yschimke/rc-players/commit/580035b5114df03379e07787d83fa0f9c78fc2d5))
* **rc-player:** settling documents invalidate per value too; the clock is sampled per frame ([#916](https://github.com/yschimke/rc-players/issues/916)) ([f407845](https://github.com/yschimke/rc-players/commit/f407845deb2f3e3dbfbfe2f3fe91163cf65ff173))

## [3.5.3](https://github.com/yschimke/rc-players/compare/v3.5.2...v3.5.3) (2026-11-15)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.28.0 ([#912](https://github.com/yschimke/rc-players/issues/912)) ([5cf249a](https://github.com/yschimke/rc-players/commit/5cf249a29a06ce1546192839942d32be9e9bfe1b))
* **rc-player:** a card whose data changes stops recomposing on every frame of its animation ([#910](https://github.com/yschimke/rc-players/issues/910)) ([a88a7c7](https://github.com/yschimke/rc-players/commit/a88a7c7f864e925ec59f8e77f27949a433b9b283))

## [3.5.2](https://github.com/yschimke/rc-players/compare/v3.5.1...v3.5.2) (2026-11-15)


### Bug Fixes

* **rc-player-edit:** bitmap fonts write no glyph spacing for a target below level 8 ([#908](https://github.com/yschimke/rc-players/issues/908)) ([92b74ae](https://github.com/yschimke/rc-players/commit/92b74ae9963ea266e9004dbfac5da0ea8ebb1c53))
* **rc-player:** a brush drawn over a background stays over it after a margin ([#907](https://github.com/yschimke/rc-players/issues/907)) ([3746884](https://github.com/yschimke/rc-players/commit/37468842cf6a67b16d0e6818def2f2fbdd8615f8))

## [3.5.1](https://github.com/yschimke/rc-players/compare/v3.5.0...v3.5.1) (2026-11-14)


### Bug Fixes

* **compose:** flat tap targets report their full touch bounds to accessibility ([#905](https://github.com/yschimke/rc-players/issues/905)) ([f688d05](https://github.com/yschimke/rc-players/commit/f688d05720498a527c9a51bcde25a7efcbdcb8e3))

## [3.5.0](https://github.com/yschimke/rc-players/compare/v3.4.0...v3.5.0) (2026-11-14)


### Features

* **compose:** flatten plain clickables as tap targets ([#901](https://github.com/yschimke/rc-players/issues/901)) ([2e636e2](https://github.com/yschimke/rc-players/commit/2e636e2d39da4fc1a6493f090bb964befcfe7e05))


### Bug Fixes

* **compose:** keep clickables a flat tap target cannot stand in for composed ([#904](https://github.com/yschimke/rc-players/issues/904)) ([e721686](https://github.com/yschimke/rc-players/commit/e721686838e05c06e0df268016f9f571ab1eb654))


### Performance Improvements

* **compose:** compose a reused lazy-list card once ([#902](https://github.com/yschimke/rc-players/issues/902)) ([d6bde88](https://github.com/yschimke/rc-players/commit/d6bde8839efe206797bc5c65ea0201319e46c5f7))
* **compose:** follow the clock only in draws that read it ([#900](https://github.com/yschimke/rc-players/issues/900)) ([8391fcd](https://github.com/yschimke/rc-players/commit/8391fcd98520b9b2e0874d7df97022b2d9a1a9c1))

## [3.4.0](https://github.com/yschimke/rc-players/compare/v3.3.1...v3.4.0) (2026-11-14)


### Features

* **compose:** add clear() and trimToSize() to RcPreparedDocumentCache ([#899](https://github.com/yschimke/rc-players/issues/899)) ([7df9c05](https://github.com/yschimke/rc-players/commit/7df9c05ac306b69e8b6fe27edc62d4e9573a406e))
* **compose:** flatten components whose visibility is data ([#895](https://github.com/yschimke/rc-players/issues/895)) ([909fb3c](https://github.com/yschimke/rc-players/commit/909fb3c5c04d84c65a91a1816d307c1cf4c38ef3))

## [3.3.1](https://github.com/yschimke/rc-players/compare/v3.3.0...v3.3.1) (2026-11-14)


### Bug Fixes

* **compose:** keep a rounded-clipped group with composed children off the flat path ([#893](https://github.com/yschimke/rc-players/issues/893)) ([8e12b72](https://github.com/yschimke/rc-players/commit/8e12b729f0a5e78b92104e1b1ba32fe219a19e25))

## [3.3.0](https://github.com/yschimke/rc-players/compare/v3.2.0...v3.3.0) (2026-11-14)


### Features

* **compose:** lay out a container's plain components in one node (experimental) ([#891](https://github.com/yschimke/rc-players/issues/891)) ([1946522](https://github.com/yschimke/rc-players/commit/194652203f0b06565c4068c6002e75aff2459c43))


### Bug Fixes

* **deps:** update dependency playwright to v1.65.1 ([#889](https://github.com/yschimke/rc-players/issues/889)) ([10353c2](https://github.com/yschimke/rc-players/commit/10353c238dc9e890d61a0dfab4e1fdac0f6cba36))


### Performance Improvements

* **compose:** cut what a scrolling list pays per visible card ([#888](https://github.com/yschimke/rc-players/issues/888)) ([7cd1af0](https://github.com/yschimke/rc-players/commit/7cd1af000ddd3b5e71c54cd938ee32f02179340a))

## [3.2.0](https://github.com/yschimke/rc-players/compare/v3.1.3...v3.2.0) (2026-11-13)


### Features

* **compose:** prepare documents off the main thread and stop re-doing per-document work per card ([#885](https://github.com/yschimke/rc-players/issues/885)) ([a01d33f](https://github.com/yschimke/rc-players/commit/a01d33f1b07ddb68553e3d41733206dcf8ccf9f1))

## [3.1.3](https://github.com/yschimke/rc-players/compare/v3.1.2...v3.1.3) (2026-11-13)


### Bug Fixes

* **creation:** a canvas's measured size names its CanvasContent in documents up to API level 7 ([#875](https://github.com/yschimke/rc-players/issues/875)) ([541e99b](https://github.com/yschimke/rc-players/commit/541e99bf90e4fb8876241d7223e2056df1eb3296))
* **edit:** adaptTo writes the forms the writer writes for levels up to 7, and refuses what it cannot ([#876](https://github.com/yschimke/rc-players/issues/876)) ([d4e8e73](https://github.com/yschimke/rc-players/commit/d4e8e731521bf943ecdb385281af9176efe533c3))

## [3.1.2](https://github.com/yschimke/rc-players/compare/v3.1.1...v3.1.2) (2026-11-12)


### Bug Fixes

* **player:** a gone component with a ComponentValue takes no room in its parent ([#873](https://github.com/yschimke/rc-players/issues/873)) ([428cfef](https://github.com/yschimke/rc-players/commit/428cfef75e20e4887492f2dd03694369956b4420))

## [3.1.1](https://github.com/yschimke/rc-players/compare/v3.1.0...v3.1.1) (2026-11-12)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.43.0 ([#872](https://github.com/yschimke/rc-players/issues/872)) ([bf071cf](https://github.com/yschimke/rc-players/commit/bf071cfdcec3ba27a52b4a6815d92e57c1b29dd8))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.5 ([#866](https://github.com/yschimke/rc-players/issues/866)) ([0e67877](https://github.com/yschimke/rc-players/commit/0e67877598da63bf8e434a4ffd042ce679ccaae3))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.7 ([#871](https://github.com/yschimke/rc-players/issues/871)) ([2e289ec](https://github.com/yschimke/rc-players/commit/2e289ec9bd3bb9c3532e03dc2f3689dd5aa0f3d3))
* **edit:** a text's length is not a read of an id when folding constants ([#868](https://github.com/yschimke/rc-players/issues/868)) ([e2031ec](https://github.com/yschimke/rc-players/commit/e2031ecc55d28cc7e492efae465b94fdf9f5f096))

## [3.1.0](https://github.com/yschimke/rc-players/compare/v3.0.0...v3.1.0) (2026-11-12)


### Features

* coreTextAsBitmapFonts draws constant colours as tinted white masks ([#863](https://github.com/yschimke/rc-players/issues/863)) ([07a8a30](https://github.com/yschimke/rc-players/commit/07a8a305a9b15d1eaf1051820196c7bb7f837432))
* **creation:** a capture Profile, and declarations written where AndroidX's writer writes them ([#865](https://github.com/yschimke/rc-players/issues/865)) ([0c1eecb](https://github.com/yschimke/rc-players/commit/0c1eecbbac932b578877c15f368e51ae608a1e2b))

## [3.0.0](https://github.com/yschimke/rc-players/compare/v2.33.0...v3.0.0) (2026-11-11)


### ⚠ BREAKING CHANGES

* **creation:** move the creation API to its own package and split it into modules ([#862](https://github.com/yschimke/rc-players/issues/862))

### Features

* **creation:** carry the creation API AndroidX no longer keeps Android-only ([#856](https://github.com/yschimke/rc-players/issues/856)) ([55c53d8](https://github.com/yschimke/rc-players/commit/55c53d812cbb32478053fc91645a890f1393370f))
* **creation:** move the creation API to its own package and split it into modules ([#862](https://github.com/yschimke/rc-players/issues/862)) ([9ceca16](https://github.com/yschimke/rc-players/commit/9ceca16a8644610afb781207c3952d2d453dfda8))
* **creation:** refresh the fork to androidx-main 21a1a95e4 ([#851](https://github.com/yschimke/rc-players/issues/851)) ([5a620c8](https://github.com/yschimke/rc-players/commit/5a620c84f8611640726672e2d1629e174426dbe7))


### Bug Fixes

* **creation:** patch the bugs carried in from upstream's text ([#860](https://github.com/yschimke/rc-players/issues/860)) ([b482194](https://github.com/yschimke/rc-players/commit/b482194e56d6418a78329243ee4160f67abb517a))
* **creation:** write verticalScroll as vertical and horizontalScroll as horizontal ([#854](https://github.com/yschimke/rc-players/issues/854)) ([aa1a014](https://github.com/yschimke/rc-players/commit/aa1a01406f3cf99e1468c6365a8c6d99087174d8))
* **creation:** write what the canvas is asked to draw ([#857](https://github.com/yschimke/rc-players/issues/857)) ([6368c6a](https://github.com/yschimke/rc-players/commit/6368c6a1fea0e5df4bc3f20880017b59c8a10c27))
* **deps:** update dependency com.google.testparameterinjector:test-parameter-injector to v1.25 ([#859](https://github.com/yschimke/rc-players/issues/859)) ([b1c4377](https://github.com/yschimke/rc-players/commit/b1c437708c36ff34790dcca2802b9fa3678c335b))
* **deps:** update dependency org.jetbrains.kotlinx:kotlinx-serialization-json to v1.13.0 ([#861](https://github.com/yschimke/rc-players/issues/861)) ([cbfb190](https://github.com/yschimke/rc-players/commit/cbfb190238389b92749a7eda97de3f3d3893b044))
* **player:** import the AndroidX player fixes to androidx-main 21a1a95e4 ([#852](https://github.com/yschimke/rc-players/issues/852)) ([77c41d6](https://github.com/yschimke/rc-players/commit/77c41d6e38200f80cafd4010b921692cbe7a8c2a))

## [2.33.0](https://github.com/yschimke/rc-players/compare/v2.32.1...v2.33.0) (2026-11-11)


### Features

* **creation:** write free-standing touch expressions from the fork ([#849](https://github.com/yschimke/rc-players/issues/849)) ([b296124](https://github.com/yschimke/rc-players/commit/b296124322860f1970a57f67c3a9dd9f13290831))

## [2.32.1](https://github.com/yschimke/rc-players/compare/v2.32.0...v2.32.1) (2026-11-10)


### Bug Fixes

* **edit:** fold a float expression that reads an integer id ([#846](https://github.com/yschimke/rc-players/issues/846)) ([9c49a98](https://github.com/yschimke/rc-players/commit/9c49a989c1984254b752cb36dfbc4579a1b432c0))

## [2.32.0](https://github.com/yschimke/rc-players/compare/v2.31.1...v2.32.0) (2026-11-10)


### Features

* profiles without player features, not just operations ([#843](https://github.com/yschimke/rc-players/issues/843)) ([b7bf637](https://github.com/yschimke/rc-players/commit/b7bf6374b74485c465e65d5aef1ede222162fded))


### Bug Fixes

* **edit:** remove a baked widget's constant state layouts ([#844](https://github.com/yschimke/rc-players/issues/844)) ([40261f8](https://github.com/yschimke/rc-players/commit/40261f82cd8d26657ac63d15bd88245a39e4af22))

## [2.31.1](https://github.com/yschimke/rc-players/compare/v2.31.0...v2.31.1) (2026-11-10)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.4 ([#841](https://github.com/yschimke/rc-players/issues/841)) ([e4c360e](https://github.com/yschimke/rc-players/commit/e4c360e6c469bb4b60b1944c00770f5691f764f5))
* recover host-density documents for the platform widget player ([#840](https://github.com/yschimke/rc-players/issues/840)) ([5e79b32](https://github.com/yschimke/rc-players/commit/5e79b32cd44ccfa4809fbd3bb3ef4ff7cbb2bab4))

## [2.31.0](https://github.com/yschimke/rc-players/compare/v2.30.0...v2.31.0) (2026-11-09)


### Features

* **compose:** share one prepared document between players of the same template ([#838](https://github.com/yschimke/rc-players/issues/838)) ([71b1157](https://github.com/yschimke/rc-players/commit/71b1157a54fc834bad72ce28eaa38ad917b521e1))

## [2.30.0](https://github.com/yschimke/rc-players/compare/v2.29.0...v2.30.0) (2026-11-09)


### Features

* **creation:** refresh the AndroidX fork to androidx-main 1448d6497 ([#837](https://github.com/yschimke/rc-players/issues/837)) ([32779b3](https://github.com/yschimke/rc-players/commit/32779b313bd21a906a7a749c6be1fbb283dfe086))
* **web:** expose the player root layout measured size ([#835](https://github.com/yschimke/rc-players/issues/835)) ([58a06e2](https://github.com/yschimke/rc-players/commit/58a06e284ffbdbe58e8d7abc3ef2b498a9d57c60))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.42.0 ([#833](https://github.com/yschimke/rc-players/issues/833)) ([75f31a0](https://github.com/yschimke/rc-players/commit/75f31a0a0fd939c4014534cc601dc110469f73f2))
* **web:** retain font height for empty text ([#836](https://github.com/yschimke/rc-players/issues/836)) ([6f185a2](https://github.com/yschimke/rc-players/commit/6f185a20b35db69515ba7b7bb615ef90eab32529))

## [2.29.0](https://github.com/yschimke/rc-players/compare/v2.28.0...v2.29.0) (2026-11-07)


### Features

* decode, play and author Remote Compose 2D vertex meshes ([#830](https://github.com/yschimke/rc-players/issues/830)) ([b7f5089](https://github.com/yschimke/rc-players/commit/b7f508930957273ec2e66a8cc625f3625a3fbacd))

## [2.28.0](https://github.com/yschimke/rc-players/compare/v2.27.0...v2.28.0) (2026-11-07)


### Features

* author AGSL runtime shaders with RemoteBrush.runtimeShader ([#826](https://github.com/yschimke/rc-players/issues/826)) ([ab464de](https://github.com/yschimke/rc-players/commit/ab464de424bb69e879030b66de25bd7d7c277d07))
* OkHttp as the Ktor engine on Android and the JVM, and an injectable client for document images ([#825](https://github.com/yschimke/rc-players/issues/825)) ([e64d9f0](https://github.com/yschimke/rc-players/commit/e64d9f0e12496a91ebeef548610cd45899c8d1bf))
* **rc-widget:** notification RemoteViews that Android 17 shows ([#828](https://github.com/yschimke/rc-players/issues/828)) ([7d85446](https://github.com/yschimke/rc-players/commit/7d8544634d659e06fa5e1b86d706e45382d6a0aa))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.41.0 ([#823](https://github.com/yschimke/rc-players/issues/823)) ([e8412bf](https://github.com/yschimke/rc-players/commit/e8412bf782431b985adc2fbc09325d1723ec8914))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.3 ([#827](https://github.com/yschimke/rc-players/issues/827)) ([52ba00f](https://github.com/yschimke/rc-players/commit/52ba00f4f0ea3c0304c047770a318c1a567dc919))

## [2.27.0](https://github.com/yschimke/rc-players/compare/v2.26.0...v2.27.0) (2026-11-07)


### Features

* **edit:** report measured sizes read in state layout branches on Android 16 ([#819](https://github.com/yschimke/rc-players/issues/819)) ([031749f](https://github.com/yschimke/rc-players/commit/031749f84048dae9f8682a66b55a6af0b86fa4f5))
* rasterize text for bitmap fonts on Android too ([#822](https://github.com/yschimke/rc-players/issues/822)) ([bbcde26](https://github.com/yschimke/rc-players/commit/bbcde26fd6d8ca77cd013c53a2a620846c9c86e1))


### Bug Fixes

* draw a bitmap font's glyphs whole where they stand outside their line ([#821](https://github.com/yschimke/rc-players/issues/821)) ([0b88c36](https://github.com/yschimke/rc-players/commit/0b88c365322043523e934ffe4e0530c7720340f9))

## [2.26.0](https://github.com/yschimke/rc-players/compare/v2.25.0...v2.26.0) (2026-11-06)


### Features

* draw the launcher's TextLayout from bitmap fonts too ([#817](https://github.com/yschimke/rc-players/issues/817)) ([594d0a6](https://github.com/yschimke/rc-players/commit/594d0a6f3cd0282670f498b7c18d1dceae7e29e3))

## [2.25.0](https://github.com/yschimke/rc-players/compare/v2.24.0...v2.25.0) (2026-11-06)


### Features

* coreTextAsBitmapFonts draws chosen faces from embedded bitmap fonts ([#813](https://github.com/yschimke/rc-players/issues/813)) ([7feed26](https://github.com/yschimke/rc-players/commit/7feed261c09ddbfe2c7d75cdf4a04350dd88fb7a))


### Bug Fixes

* **deps:** update ktfmt to v0.28.0 ([#811](https://github.com/yschimke/rc-players/issues/811)) ([cd243fe](https://github.com/yschimke/rc-players/commit/cd243feec69b94234239ec29f558430cb316f020))
* draw text on a path inside a canvas component ([#815](https://github.com/yschimke/rc-players/issues/815)) ([9b31400](https://github.com/yschimke/rc-players/commit/9b31400d81d09479743154530a61e9b206c414ed))
* keep RcRasterizedText's three-argument constructor and leave right-to-left text ([#814](https://github.com/yschimke/rc-players/issues/814)) ([28aa11c](https://github.com/yschimke/rc-players/commit/28aa11cfba57f68775a0820b721f480eae1bb2b3))

## [2.24.0](https://github.com/yschimke/rc-players/compare/v2.23.0...v2.24.0) (2026-11-05)


### Features

* **3d:** draw depth-needing meshes through WebGL2 on Wasm ([#797](https://github.com/yschimke/rc-players/issues/797)) ([ec6a14d](https://github.com/yschimke/rc-players/commit/ec6a14db95ff652d2f7f7c28d5ceebef7a159b8c))
* **edit:** decompile a document to Remote Compose Kotlin or a UI Builder design ([#801](https://github.com/yschimke/rc-players/issues/801)) ([543a3a2](https://github.com/yschimke/rc-players/commit/543a3a2da1016d8255cfdd39254a632e9d6aca39))
* **edit:** Wear widgets carry core text ([#807](https://github.com/yschimke/rc-players/issues/807)) ([32febb7](https://github.com/yschimke/rc-players/commit/32febb74b6c0533acac23ffd2b6e35ff3ae4385e))
* **edit:** write text font family and spacing into UI Builder designs ([#804](https://github.com/yschimke/rc-players/issues/804)) ([61e6699](https://github.com/yschimke/rc-players/commit/61e6699b856fcde07165b55a547951636ca9362f))
* **edit:** write theme text colours, ARGB colours and more modifiers into UI Builder designs ([#803](https://github.com/yschimke/rc-players/issues/803)) ([ccfbbce](https://github.com/yschimke/rc-players/commit/ccfbbce17aa1e13fed1a629d78433b1c4013ed41))
* **wasm:** play the draft 3D operations under ?extensions=3d ([#799](https://github.com/yschimke/rc-players/issues/799)) ([be01731](https://github.com/yschimke/rc-players/commit/be0173111218d7c9f93537f32b6c0a54a14e445f))
* **xr-sample:** render deforming meshes into a stereo surface (level 2) ([#796](https://github.com/yschimke/rc-players/issues/796)) ([a0681e0](https://github.com/yschimke/rc-players/commit/a0681e0cf386c890e676de9aa0fa02ad7afca13d))


### Bug Fixes

* **3d:** keep smooth normals perpendicular and vector padding at zero ([#790](https://github.com/yschimke/rc-players/issues/790)) ([21d4c3e](https://github.com/yschimke/rc-players/commit/21d4c3e505bfbf540d31cb8b15e24433d682c64a))
* **compose:** play gradients of up to 255 colours, as AndroidX does ([#805](https://github.com/yschimke/rc-players/issues/805)) ([18fb761](https://github.com/yschimke/rc-players/commit/18fb7610ac3393c4db1acb099e430166d7bd9472))
* **compose:** read a text's wire font style as AndroidX does, 1 = italic ([#806](https://github.com/yschimke/rc-players/issues/806)) ([d280621](https://github.com/yschimke/rc-players/commit/d28062142fab26c0aee9210c902088d7d42ae5b7))
* **deps:** update dependency com.android.tools.build:gradle to v9.5.1 ([#809](https://github.com/yschimke/rc-players/issues/809)) ([9c24bd0](https://github.com/yschimke/rc-players/commit/9c24bd04b0c132ff2ae59b4c3388135b3e90bd10))
* **deps:** update dependency playwright to v1.65.0 ([#810](https://github.com/yschimke/rc-players/issues/810)) ([c5f0bec](https://github.com/yschimke/rc-players/commit/c5f0bec33e006af669ded86896b3e8062455804c))

## [2.23.0](https://github.com/yschimke/rc-players/compare/v2.22.0...v2.23.0) (2026-11-04)


### Features

* **3d:** Android XR sample that hands rigid meshes to SceneCore ([#784](https://github.com/yschimke/rc-players/issues/784)) ([23fc1c6](https://github.com/yschimke/rc-players/commit/23fc1c6ea949723c3707c7e15232ff6fdd5ee272))
* draw convex 3D meshes through android.graphics.Mesh on Android 14+ ([#786](https://github.com/yschimke/rc-players/issues/786)) ([d8b0ea2](https://github.com/yschimke/rc-players/commit/d8b0ea2476ef4e6a11e44bcd73de73f7e8ec998e))
* play the draft 3D operations through an opt-in player extension ([#783](https://github.com/yschimke/rc-players/issues/783)) ([4808f4e](https://github.com/yschimke/rc-players/commit/4808f4efba7a854ba0f26dd71af2aa560cba5f19))
* rasterize depth-needing 3D draws with OpenGL ES on Android 10+ ([#788](https://github.com/yschimke/rc-players/issues/788)) ([5fe5f97](https://github.com/yschimke/rc-players/commit/5fe5f973f5993fcb742f1b0f11c8a8bd9f379e05))


### Bug Fixes

* **deps:** update dependency androidx.test.uiautomator:uiautomator to v2.4.1 ([#787](https://github.com/yschimke/rc-players/issues/787)) ([56687cc](https://github.com/yschimke/rc-players/commit/56687cc826ae571fd341bc79691ecd1069c57060))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.39.1 ([#779](https://github.com/yschimke/rc-players/issues/779)) ([6b6c8ed](https://github.com/yschimke/rc-players/commit/6b6c8ed6476e9df522a937beea8a69badf4fb7b0))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.1 ([#781](https://github.com/yschimke/rc-players/issues/781)) ([3405388](https://github.com/yschimke/rc-players/commit/34053885d274ea3323a02eccd7588ff97c91abde))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.2 ([#782](https://github.com/yschimke/rc-players/issues/782)) ([c90a345](https://github.com/yschimke/rc-players/commit/c90a345da9a87ed23d3a160ec39eb73714082fc6))


### Performance Improvements

* cheaper 3D frames on every target ([#785](https://github.com/yschimke/rc-players/issues/785)) ([097ba95](https://github.com/yschimke/rc-players/commit/097ba95c8646741bbd73d6279b9d5efef92a7473))

## [2.22.0](https://github.com/yschimke/rc-players/compare/v2.21.0...v2.22.0) (2026-10-31)


### Features

* custom visibility animations, component offscreen buffers and embedded font axes from remote-core alpha22 ([#762](https://github.com/yschimke/rc-players/issues/762)) ([87a4bdb](https://github.com/yschimke/rc-players/commit/87a4bdb5069ff431cdea8b3437c36ba7d66c86d1))
* **edit,widget:** remove or replace what a target can't play; launcher widgets per target table ([#774](https://github.com/yschimke/rc-players/issues/774)) ([ffd3ebf](https://github.com/yschimke/rc-players/commit/ffd3ebf976d81159de4a04cb320b46f9a6f69d6c))
* **edit:** convert the animation clock to the wall clock for launcher widgets ([#777](https://github.com/yschimke/rc-players/issues/777)) ([0ff87b0](https://github.com/yschimke/rc-players/commit/0ff87b01278c578f8527460f9a35abd0051b8d6a))
* **edit:** report DrawContent that Android 16 repaints until the stack overflows ([#778](https://github.com/yschimke/rc-players/issues/778)) ([d5a7fc2](https://github.com/yschimke/rc-players/commit/d5a7fc258061e27e17c7407a3f2bc83afb59ae30))


### Bug Fixes

* **apple:** compile NativeSwiftVisibilityTransitions in the Apple player app ([#768](https://github.com/yschimke/rc-players/issues/768)) ([a1dbca4](https://github.com/yschimke/rc-players/commit/a1dbca4fad084a1865657b70c7fa6daa5528aafe))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.27.0 ([#772](https://github.com/yschimke/rc-players/issues/772)) ([489e848](https://github.com/yschimke/rc-players/commit/489e848933f42e49e0d35a5827642d38b5467f0a))
* **deps:** update ktor to v3.6.1 ([#770](https://github.com/yschimke/rc-players/issues/770)) ([acf05a3](https://github.com/yschimke/rc-players/commit/acf05a3d266b88423f1f7aee34ed20e1024b0456))


### Performance Improvements

* scan text style and zIndex lookups in place ([#765](https://github.com/yschimke/rc-players/issues/765)) ([bf6068d](https://github.com/yschimke/rc-players/commit/bf6068db2b47eccbee0f9c7cb549100b18d89787))

## [2.21.0](https://github.com/yschimke/rc-players/compare/v2.20.1...v2.21.0) (2026-10-28)


### Features

* **compose:** play free-standing touch expressions (sliders) ([#759](https://github.com/yschimke/rc-players/issues/759)) ([74d30b0](https://github.com/yschimke/rc-players/commit/74d30b0110ff13635281abb89be2df3ee34b3afc))
* port AndroidX remote-compose through androidx-main 5dab33683 and bump compose-remote to alpha22 ([#757](https://github.com/yschimke/rc-players/issues/757)) ([b52e8f2](https://github.com/yschimke/rc-players/commit/b52e8f24de031937db2f6118b422b2352e354285))


### Bug Fixes

* accept a property header on Android 16 widget targets ([#755](https://github.com/yschimke/rc-players/issues/755)) ([bda6540](https://github.com/yschimke/rc-players/commit/bda65406aca2d092c9fe78c277ea7949992b7edd))
* read a DP document's literal font size in dp, as remote-core alpha22 does ([#761](https://github.com/yschimke/rc-players/issues/761)) ([50fa9dc](https://github.com/yschimke/rc-players/commit/50fa9dc28eaaf5962f32f76055c2ddf32e9376ad))

## [2.20.1](https://github.com/yschimke/rc-players/compare/v2.20.0...v2.20.1) (2026-10-27)


### Bug Fixes

* **rc-widget-creation:** compile the common metadata the release publishes ([#753](https://github.com/yschimke/rc-players/issues/753)) ([0466048](https://github.com/yschimke/rc-players/commit/046604875eba148ad8c87d9f210b50762fcba62e))

## [2.20.0](https://github.com/yschimke/rc-players/compare/v2.19.0...v2.20.0) (2026-10-27)


### Features

* add rc-widget libraries for launcher and Wear widgets ([#752](https://github.com/yschimke/rc-players/issues/752)) ([6c53095](https://github.com/yschimke/rc-players/commit/6c53095356aaea4b951ea2a7768fb6e34a584416))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.25.1 ([#741](https://github.com/yschimke/rc-players/issues/741)) ([2227be4](https://github.com/yschimke/rc-players/commit/2227be43ecfa5695e231c4be93728e831efd6e82))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.26.0 ([#751](https://github.com/yschimke/rc-players/issues/751)) ([0c0b4f3](https://github.com/yschimke/rc-players/commit/0c0b4f32ae641b7a1303b69b3db33188c70639b8))

## [2.19.0](https://github.com/yschimke/rc-players/compare/v2.18.0...v2.19.0) (2026-10-24)


### Features

* add a Linux desktop viewer and attach it to each release ([#747](https://github.com/yschimke/rc-players/issues/747)) ([d0c0394](https://github.com/yschimke/rc-players/commit/d0c0394deaacacc1e8e6bdc26168b9a38cabc657))


### Bug Fixes

* **creation-compose:** draw a drawWithContent after padding inside it, as AndroidX does ([#749](https://github.com/yschimke/rc-players/issues/749)) ([9cc1149](https://github.com/yschimke/rc-players/commit/9cc114926eb9eb3cbc16cf26eee408a9b2d302d9))

## [2.18.0](https://github.com/yschimke/rc-players/compare/v2.17.5...v2.18.0) (2026-10-24)


### Features

* **compose:** add the cmp-android rc-compare render harness ([#745](https://github.com/yschimke/rc-players/issues/745)) ([62afdec](https://github.com/yschimke/rc-players/commit/62afdec79ba20bcc8950c88f6ebf204748c1c39a))


### Bug Fixes

* **creation:** component sizes refer to the last component written, as AndroidX's do ([#746](https://github.com/yschimke/rc-players/issues/746)) ([0220f26](https://github.com/yschimke/rc-players/commit/0220f26ed37ddd4083162076dafa33a57a6225d9))
* **creation:** write the border modifier at AndroidX's wire version ([#743](https://github.com/yschimke/rc-players/issues/743)) ([c8cb653](https://github.com/yschimke/rc-players/commit/c8cb65312b01372cc75aba96804f6ee43ca47099))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.24.1 ([#739](https://github.com/yschimke/rc-players/issues/739)) ([4b5f720](https://github.com/yschimke/rc-players/commit/4b5f7208ef7a4fdba160a1889f674c67b245a2dc))

## [2.17.5](https://github.com/yschimke/rc-players/compare/v2.17.4...v2.17.5) (2026-10-23)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.38.0 ([#720](https://github.com/yschimke/rc-players/issues/720)) ([1646e98](https://github.com/yschimke/rc-players/commit/1646e985d3202f57109c30f0fdb43c91f7bf3b83))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.39.0 ([#732](https://github.com/yschimke/rc-players/issues/732)) ([9685c6c](https://github.com/yschimke/rc-players/commit/9685c6c64c8fc6e18547099a7d06bd8539c0942f))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.24.0 ([#733](https://github.com/yschimke/rc-players/issues/733)) ([1f3a064](https://github.com/yschimke/rc-players/commit/1f3a0642cb80feeeeabc53c1f4d04d894a9185b1))
* **deps:** update dependency org.jetbrains.kotlinx:kotlinx-serialization-json to v1.12.0 ([#704](https://github.com/yschimke/rc-players/issues/704)) ([6a11293](https://github.com/yschimke/rc-players/commit/6a1129359243c880107c43467dd399e39b590246))
* keep a reused player's pictures and size across documents ([#734](https://github.com/yschimke/rc-players/issues/734)) ([e9112f7](https://github.com/yschimke/rc-players/commit/e9112f7c8583018b821325e0d9657d208e677007))

## [2.17.4](https://github.com/yschimke/rc-players/compare/v2.17.3...v2.17.4) (2026-10-22)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.22.0 ([#721](https://github.com/yschimke/rc-players/issues/721)) ([19e883a](https://github.com/yschimke/rc-players/commit/19e883a35cbd2f018afb5b3bbbd707f2b269aee0))


### Performance Improvements

* repaint, not recompose, for geometry only drawing reads ([#723](https://github.com/yschimke/rc-players/issues/723)) ([c6bd848](https://github.com/yschimke/rc-players/commit/c6bd848c9905f1c220d95a784678b5fbd1f4d1e7))

## [2.17.3](https://github.com/yschimke/rc-players/compare/v2.17.2...v2.17.3) (2026-10-22)


### Bug Fixes

* schedule clock frames from what the player reads, not a byte scan ([#716](https://github.com/yschimke/rc-players/issues/716)) ([d640214](https://github.com/yschimke/rc-players/commit/d6402148639c372a2c211bedeae6141f33b3bd8b))

## [2.17.2](https://github.com/yschimke/rc-players/compare/v2.17.1...v2.17.2) (2026-10-21)


### Bug Fixes

* **deps:** update androidx to v2.0.5 ([#713](https://github.com/yschimke/rc-players/issues/713)) ([0eec75c](https://github.com/yschimke/rc-players/commit/0eec75c71ba1f2b04f4ab5342161a9bb17b6059c))
* stop a dragged scrolling list redoing work in the cards it moves ([#715](https://github.com/yschimke/rc-players/issues/715)) ([51be77a](https://github.com/yschimke/rc-players/commit/51be77adfd01de5053d4dbbf6123f91b1b531eac))

## [2.17.1](https://github.com/yschimke/rc-players/compare/v2.17.0...v2.17.1) (2026-10-21)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.21.4 ([#707](https://github.com/yschimke/rc-players/issues/707)) ([02c05be](https://github.com/yschimke/rc-players/commit/02c05be5970f453f2e4db897cf66c2dde91efdc6))
* **deps:** update dependency pixelmatch to v8 ([#708](https://github.com/yschimke/rc-players/issues/708)) ([fd416ee](https://github.com/yschimke/rc-players/commit/fd416ee4a08ac9478fc0743c633c916241c3cd2f))
* stop a player in a scrolling list redoing work on every frame ([#709](https://github.com/yschimke/rc-players/issues/709)) ([97bd88d](https://github.com/yschimke/rc-players/commit/97bd88d8f20deb7219fff30e65474c64222ff2e0))
* stop publishing touch once an ancestor takes the gesture ([#711](https://github.com/yschimke/rc-players/issues/711)) ([ba09ebb](https://github.com/yschimke/rc-players/commit/ba09ebb4b485c4aef871555d5afc86cd9a621df1))

## [2.17.0](https://github.com/yschimke/rc-players/compare/v2.16.1...v2.17.0) (2026-10-20)


### Features

* ship baseline profiles in the Android player AARs ([#705](https://github.com/yschimke/rc-players/issues/705)) ([12ca35f](https://github.com/yschimke/rc-players/commit/12ca35f4babf3536eff80768fe1c2894789d20b8))


### Bug Fixes

* cancel delayed TypeScript player repaints on stop ([#697](https://github.com/yschimke/rc-players/issues/697)) ([4bacf4d](https://github.com/yschimke/rc-players/commit/4bacf4d22c24ecec3ad2d58939b296aab5e04bea))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.37.0 ([#702](https://github.com/yschimke/rc-players/issues/702)) ([692a7b7](https://github.com/yschimke/rc-players/commit/692a7b777d164e9a57d8cec83e8715d4e5f24090))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.21.0 ([#703](https://github.com/yschimke/rc-players/issues/703)) ([6e2da32](https://github.com/yschimke/rc-players/commit/6e2da32f43cf3ec81eb17e3c56e972cb82c5df51))
* reject failed TypeScript document HTTP requests ([#698](https://github.com/yschimke/rc-players/issues/698)) ([7f7265a](https://github.com/yschimke/rc-players/commit/7f7265abd69ecbb6ef8fe1f6ab4761149b6128e0))

## [2.16.1](https://github.com/yschimke/rc-players/compare/v2.16.0...v2.16.1) (2026-10-18)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.18.8 ([#695](https://github.com/yschimke/rc-players/issues/695)) ([affadfe](https://github.com/yschimke/rc-players/commit/affadfe54e452974517949ac5981672388abb044))
* publish the input-enabled TypeScript bundle ([#693](https://github.com/yschimke/rc-players/issues/693)) ([578e92c](https://github.com/yschimke/rc-players/commit/578e92c74995beaa7614ca4e15fd03aae84973b5))

## [2.16.0](https://github.com/yschimke/rc-players/compare/v2.15.0...v2.16.0) (2026-10-18)


### Features

* add portable editable input components ([#691](https://github.com/yschimke/rc-players/issues/691)) ([6e9e7e7](https://github.com/yschimke/rc-players/commit/6e9e7e7ebc7efeb62a9598664bfdafcf5e0d4a5a))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.36.0 ([#688](https://github.com/yschimke/rc-players/issues/688)) ([533b435](https://github.com/yschimke/rc-players/commit/533b43547cf0e3663a86d59905afadcbdcda1a87))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.18.7 ([#690](https://github.com/yschimke/rc-players/issues/690)) ([22cdaff](https://github.com/yschimke/rc-players/commit/22cdaff29b4b9a08442ffd0a76dba66a6633a21b))

## [2.15.0](https://github.com/yschimke/rc-players/compare/v2.14.0...v2.15.0) (2026-10-17)


### Features

* **compose:** report text layouts and click actions to the coordinates listener ([#684](https://github.com/yschimke/rc-players/issues/684)) ([4f379c3](https://github.com/yschimke/rc-players/commit/4f379c3091fb7d6e379bbd173999e89d99298894))


### Bug Fixes

* **compose:** report a text's layout only when it is placed ([#687](https://github.com/yschimke/rc-players/issues/687)) ([5be7bb8](https://github.com/yschimke/rc-players/commit/5be7bb85e53c9a6caa83cf66bcd956f8cde5c660))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.18.6 ([#683](https://github.com/yschimke/rc-players/issues/683)) ([09c5a46](https://github.com/yschimke/rc-players/commit/09c5a465743d8ed9ca22983063a029e840ced9c8))
* **deps:** update dependency org.ow2.asm:asm to v9.11.1 ([#686](https://github.com/yschimke/rc-players/issues/686)) ([125686a](https://github.com/yschimke/rc-players/commit/125686a9ec217ed54c4246b5fcc6cd6343a566e4))

## [2.14.0](https://github.com/yschimke/rc-players/compare/v2.13.1...v2.14.0) (2026-10-17)


### Features

* let a host pause a player's never-ending frame loops ([#681](https://github.com/yschimke/rc-players/issues/681)) ([65476d9](https://github.com/yschimke/rc-players/commit/65476d9cfd3677baf4a7717640fc0597976aa3de))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.18.5 ([#677](https://github.com/yschimke/rc-players/issues/677)) ([0b7a148](https://github.com/yschimke/rc-players/commit/0b7a1486837a6aa47943299f8b282024062d4bdb))
* re-render the live session for render-time reads, and skip redundant work ([#679](https://github.com/yschimke/rc-players/issues/679)) ([009d5d9](https://github.com/yschimke/rc-players/commit/009d5d9c0c90457cd27c1d852c6290a0aca0b1bd))

## [2.13.1](https://github.com/yschimke/rc-players/compare/v2.13.0...v2.13.1) (2026-10-16)


### Bug Fixes

* ask for the player's never-ending frame loops as infinite animations ([#678](https://github.com/yschimke/rc-players/issues/678)) ([a23d9a7](https://github.com/yschimke/rc-players/commit/a23d9a7127a16a8efef2c9fe9e95a1911bd0cf38))
* **deps:** update dependency androidx.annotation:annotation to v1.11.0 ([#674](https://github.com/yschimke/rc-players/issues/674)) ([0b7d6b5](https://github.com/yschimke/rc-players/commit/0b7d6b553fd1b60726eee879445fe337d1893b31))
* **deps:** update tapmoc to v0.5.0 ([#661](https://github.com/yschimke/rc-players/issues/661)) ([1399298](https://github.com/yschimke/rc-players/commit/1399298d714fde6694b400cb99387cd0d77476ea))
* publish creation-compose variants a consumer can select ([#676](https://github.com/yschimke/rc-players/issues/676)) ([bc6c54e](https://github.com/yschimke/rc-players/commit/bc6c54e81a54d86bc5d7276696a9bb3b984111a1))

## [2.13.0](https://github.com/yschimke/rc-players/compare/v2.12.0...v2.13.0) (2026-10-16)


### Features

* creation in rc-players with a document/live host bridge ([#672](https://github.com/yschimke/rc-players/issues/672)) ([deb2d0e](https://github.com/yschimke/rc-players/commit/deb2d0e6ccfe1ee44e7651f9b1a4e82ea6a976aa))


### Bug Fixes

* **deps:** update compose-multiplatform to v1.12.2 ([#670](https://github.com/yschimke/rc-players/issues/670)) ([343ab19](https://github.com/yschimke/rc-players/commit/343ab19b78b71d4f9b594283873fa7f29cef27c8))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.31.0 ([#660](https://github.com/yschimke/rc-players/issues/660)) ([d16d23d](https://github.com/yschimke/rc-players/commit/d16d23d42f9f5f89edd4378b7a0b4357763e4c96))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.32.0 ([#665](https://github.com/yschimke/rc-players/issues/665)) ([249e2d0](https://github.com/yschimke/rc-players/commit/249e2d0e8ea65eceb722fe24a092d509b65136f1))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.33.0 ([#669](https://github.com/yschimke/rc-players/issues/669)) ([04e426b](https://github.com/yschimke/rc-players/commit/04e426b73569a3f4b36ebecf7018e00036a35e40))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.35.0 ([#673](https://github.com/yschimke/rc-players/issues/673)) ([fab25ad](https://github.com/yschimke/rc-players/commit/fab25ad22413bb0472d8ab69823db26c98589fd7))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.16.1 ([#659](https://github.com/yschimke/rc-players/issues/659)) ([45db73e](https://github.com/yschimke/rc-players/commit/45db73e54b3aec2f52d881f046b253fee4b252bf))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.16.2 ([#663](https://github.com/yschimke/rc-players/issues/663)) ([80fcb05](https://github.com/yschimke/rc-players/commit/80fcb05b04a9a254ba50239e9f978dd90c8f5df4))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.18.1 ([#671](https://github.com/yschimke/rc-players/issues/671)) ([006d973](https://github.com/yschimke/rc-players/commit/006d973f2e988b5792a4603876a3b220325761ad))
* **deps:** update dependency playwright to v1.64.1 ([#664](https://github.com/yschimke/rc-players/issues/664)) ([a162bb8](https://github.com/yschimke/rc-players/commit/a162bb8a4c129f290c54f4f054431fd5d6254da1))

## [2.12.0](https://github.com/yschimke/rc-players/compare/v2.11.0...v2.12.0) (2026-10-12)


### Features

* combine two documents into one state layout with shared elements ([#649](https://github.com/yschimke/rc-players/issues/649)) ([2dd9501](https://github.com/yschimke/rc-players/commit/2dd9501060a94fef501f3a135d40100773a4419d))
* keep text styling on players without CoreText by drawing it ([#651](https://github.com/yschimke/rc-players/issues/651)) ([990537e](https://github.com/yschimke/rc-players/commit/990537ec9a48c82f72a5edadf2c664b221ab8399))


### Bug Fixes

* **compose:** place out-of-table Box/Row/Column positions at start/top like AndroidX ([#653](https://github.com/yschimke/rc-players/issues/653)) ([f165ec9](https://github.com/yschimke/rc-players/commit/f165ec91e81a65a7c8f3bb3d90e31c9bfe833b97))
* **deps:** update androidx ([#654](https://github.com/yschimke/rc-players/issues/654)) ([ff885d7](https://github.com/yschimke/rc-players/commit/ff885d7223efef93c72d5a9c2d01da06224a3bc7))
* **deps:** update dependency org.jetbrains.compose.ui:ui-test-desktop to v1.12.1 ([#655](https://github.com/yschimke/rc-players/issues/655)) ([bedba2d](https://github.com/yschimke/rc-players/commit/bedba2d0cc1724f37e3be42ec845b4fe8e820243))
* **deps:** update dependency org.ow2.asm:asm to v9.11 ([#656](https://github.com/yschimke/rc-players/issues/656)) ([db04d73](https://github.com/yschimke/rc-players/commit/db04d731a02949883cadff1451c188d574c10991))
* **deps:** update dependency playwright to v1.64.0 ([#657](https://github.com/yschimke/rc-players/issues/657)) ([4553689](https://github.com/yschimke/rc-players/commit/45536896b3998542d2c5e3a5e5536450efe7025e))

## [2.11.0](https://github.com/yschimke/rc-players/compare/v2.10.0...v2.11.0) (2026-10-12)


### Features

* ship rc-swift-render, the native AppKit player as a render tool ([#641](https://github.com/yschimke/rc-players/issues/641)) ([cbf1c7f](https://github.com/yschimke/rc-players/commit/cbf1c7f609a9ade715f6203e53ba0970b422d740))


### Bug Fixes

* build the native player's haptics on visionOS ([#645](https://github.com/yschimke/rc-players/issues/645)) ([2925e96](https://github.com/yschimke/rc-players/commit/2925e96e3057feb38f3fae787a404ad73805c50c))
* build the sample Apple player with the native player's new sources ([#646](https://github.com/yschimke/rc-players/issues/646)) ([8b2d817](https://github.com/yschimke/rc-players/commit/8b2d8179bd1a13d4f53b1b3057c8f438eed94d37))
* compile the document effects into the macOS player ([#642](https://github.com/yschimke/rc-players/issues/642)) ([5963e75](https://github.com/yschimke/rc-players/commit/5963e75515fe2b7ab3b8ce9a517abd5e946d3294))
* compile the macOS player with [#641](https://github.com/yschimke/rc-players/issues/641)'s shared types and Swift 6 default isolation ([#647](https://github.com/yschimke/rc-players/issues/647)) ([6c143c3](https://github.com/yschimke/rc-players/commit/6c143c355da7736cee7c7358613a923c6047c21b))
* **compose:** publish CanvasContent geometry to ComponentValue bindings ([#644](https://github.com/yschimke/rc-players/issues/644)) ([ba60ed7](https://github.com/yschimke/rc-players/commit/ba60ed7f10c45afa04f9f9e0e4c5c8dec2e7d0db))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.30.0 ([#628](https://github.com/yschimke/rc-players/issues/628)) ([5056219](https://github.com/yschimke/rc-players/commit/5056219be821dbb7e5de272e517cd0549730768b))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.16.0 ([#627](https://github.com/yschimke/rc-players/issues/627)) ([f370a7d](https://github.com/yschimke/rc-players/commit/f370a7dd2a1f89435fb19bb9849fcfbb4d7da6ab))

## [2.10.0](https://github.com/yschimke/rc-players/compare/v2.9.0...v2.10.0) (2026-10-12)


### Features

* adapt widgets for the client's display and what Android 16 reads only as literals ([d3be798](https://github.com/yschimke/rc-players/commit/d3be798f23d77ef77051111434ea2e517389cfee))

## [2.9.0](https://github.com/yschimke/rc-players/compare/v2.8.0...v2.9.0) (2026-10-12)


### Features

* add a density query parameter to the Wasm player and guard unparseable browser locales ([#637](https://github.com/yschimke/rc-players/issues/637)) ([5bcd583](https://github.com/yschimke/rc-players/commit/5bcd583fe69e7cbad6cc83c750401cc62c113d26))
* bake widgets for older players and fold what hardcoding makes constant ([#636](https://github.com/yschimke/rc-players/issues/636)) ([77e0dd7](https://github.com/yschimke/rc-players/commit/77e0dd7f34e005197b436178ddd800db956aafc9))

## [2.8.0](https://github.com/yschimke/rc-players/compare/v2.7.1...v2.8.0) (2026-10-11)


### Features

* add an optimisation pass to rc-player-edit, and decide constants conservatively ([#631](https://github.com/yschimke/rc-players/issues/631)) ([5e22e6d](https://github.com/yschimke/rc-players/commit/5e22e6dc288e3046832ecd8b69a0486e3cd46841))
* add rc-player-edit, a published library for rewriting and profiling .rc documents ([#629](https://github.com/yschimke/rc-players/issues/629)) ([4280e23](https://github.com/yschimke/rc-players/commit/4280e233aa59691eb55b162a96bf2b0ca3d1d2d5))

## [2.7.1](https://github.com/yschimke/rc-players/compare/v2.7.0...v2.7.1) (2026-10-11)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.29.0 ([#623](https://github.com/yschimke/rc-players/issues/623)) ([f1473b3](https://github.com/yschimke/rc-players/commit/f1473b35da58b1f4deed8a93dddf248f7728aff9))
* ignore undeclared named values and wrap the layout root to its content ([#626](https://github.com/yschimke/rc-players/issues/626)) ([8b548ec](https://github.com/yschimke/rc-players/commit/8b548ecfceae77232bd9263d190c7fc372199b1e))

## [2.7.0](https://github.com/yschimke/rc-players/compare/v2.6.1...v2.7.0) (2026-10-10)


### Features

* support Swift native document sounds haptics and click areas ([#621](https://github.com/yschimke/rc-players/issues/621)) ([52f9966](https://github.com/yschimke/rc-players/commit/52f99669511e74d86ff24f9aa4668c9c0c2320b5))

## [2.6.1](https://github.com/yschimke/rc-players/compare/v2.6.0...v2.6.1) (2026-10-10)


### Bug Fixes

* order Swift native resolver arguments ([#619](https://github.com/yschimke/rc-players/issues/619)) ([aabdfb0](https://github.com/yschimke/rc-players/commit/aabdfb0a937169c86161c4928d65bf62135e8d0b))

## [2.6.0](https://github.com/yschimke/rc-players/compare/v2.5.0...v2.6.0) (2026-10-10)


### Features

* load native Swift images with Apple URLSession ([#617](https://github.com/yschimke/rc-players/issues/617)) ([4977be5](https://github.com/yschimke/rc-players/commit/4977be57c002776bfad8c0879fd254b678f2ff10))

## [2.5.0](https://github.com/yschimke/rc-players/compare/v2.4.0...v2.5.0) (2026-10-10)


### Features

* add Coil image loading and upstream CMP player support ([#613](https://github.com/yschimke/rc-players/issues/613)) ([bce0ea9](https://github.com/yschimke/rc-players/commit/bce0ea99f5ddef32787e2912793f68190fd2cb25))


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.24.0 ([#607](https://github.com/yschimke/rc-players/issues/607)) ([0065993](https://github.com/yschimke/rc-players/commit/0065993ce48b52f28a91ced72416af425760cc8a))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.25.0 ([#610](https://github.com/yschimke/rc-players/issues/610)) ([ac86ed5](https://github.com/yschimke/rc-players/commit/ac86ed5b06d82a22d87a6320dc90de11e77d2646))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.26.0 ([#616](https://github.com/yschimke/rc-players/issues/616)) ([7462803](https://github.com/yschimke/rc-players/commit/746280309e5fea7f4a24b369830ffa8c2ad473f1))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.15.1 ([#608](https://github.com/yschimke/rc-players/issues/608)) ([4d55423](https://github.com/yschimke/rc-players/commit/4d5542367c9c83c2df10c802c8695ea9301ef879))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.15.2 ([#612](https://github.com/yschimke/rc-players/issues/612)) ([7048fa2](https://github.com/yschimke/rc-players/commit/7048fa2a0c840be9884eb9cca5f97eff72517b63))
* **native:** preserve SRC_IN alpha and reject unsupported filters ([#614](https://github.com/yschimke/rc-players/issues/614)) ([8206162](https://github.com/yschimke/rc-players/commit/82061629817e884e2eedb7f5ab382445ec9660c3))

## [2.4.0](https://github.com/yschimke/rc-players/compare/v2.3.0...v2.4.0) (2026-10-09)


### Features

* **compose:** play a component's own enter and exit when its StateLayout branch switches ([#606](https://github.com/yschimke/rc-players/issues/606)) ([a725cc8](https://github.com/yschimke/rc-players/commit/a725cc8a034e2385162bc402ad5c86da8eb7445e))


### Bug Fixes

* **compose:** match shared elements by their AnimationSpec id ([#604](https://github.com/yschimke/rc-players/issues/604)) ([9ed616f](https://github.com/yschimke/rc-players/commit/9ed616f22b18cc17bc853cb6d5c33ed838072208))

## [2.3.0](https://github.com/yschimke/rc-players/compare/v2.2.1...v2.3.0) (2026-10-09)


### Features

* **fonts:** vendor variable fonts everywhere, Lobster Two aside ([#597](https://github.com/yschimke/rc-players/issues/597)) ([e3cd170](https://github.com/yschimke/rc-players/commit/e3cd170a8a5ed62e11f6c08a0a0e65f93372b20a))
* **wasm:** drive the player by postMessage so it embeds cross-origin ([#602](https://github.com/yschimke/rc-players/issues/602)) ([5e9303f](https://github.com/yschimke/rc-players/commit/5e9303f242c705c90f92c04a54c989d4e10d3812))
* **wasm:** rcPlayerLoadBytes, an embed library and a two-player comparison page ([#600](https://github.com/yschimke/rc-players/issues/600)) ([ecc4553](https://github.com/yschimke/rc-players/commit/ecc45539061d0199cfc0be64553b2e7778c1d128))


### Bug Fixes

* **compose:** play draw-list sounds and keep clock-bound graphics layers moving ([#599](https://github.com/yschimke/rc-players/issues/599)) ([1a09697](https://github.com/yschimke/rc-players/commit/1a09697821d0d679d1618c1ba6fa3fa7bc531976))
* **compose:** redraw clock-driven layout canvases every frame ([#601](https://github.com/yschimke/rc-players/issues/601)) ([d5973e0](https://github.com/yschimke/rc-players/commit/d5973e08faeb2e36bf4137d478057c69a2dad030))

## [2.2.1](https://github.com/yschimke/rc-players/compare/v2.2.0...v2.2.1) (2026-10-07)


### Bug Fixes

* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.20.0 ([#591](https://github.com/yschimke/rc-players/issues/591)) ([3cbb41d](https://github.com/yschimke/rc-players/commit/3cbb41d12921f7a41f1120b0ce9e3a23213168e7))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.14.1 ([#594](https://github.com/yschimke/rc-players/issues/594)) ([3cdeb27](https://github.com/yschimke/rc-players/commit/3cdeb27b552d7b5f25e5d7debff95217d0792bec))
* play conics, slider ComponentValues and hoisted loop expressions ([#595](https://github.com/yschimke/rc-players/issues/595)) ([d910e8a](https://github.com/yschimke/rc-players/commit/d910e8a1a594e2d6d0cf34ab842cf164833194e4))
* size conic subdivision for scaled documents ([#596](https://github.com/yschimke/rc-players/issues/596)) ([2416c11](https://github.com/yschimke/rc-players/commit/2416c110593d05979b9aaf66215926622ab264ff))

## [2.2.0](https://github.com/yschimke/rc-players/compare/v2.1.4...v2.2.0) (2026-10-07)


### Features

* **compose:** apply OpenType font features a CoreText style carries ([#586](https://github.com/yschimke/rc-players/issues/586)) ([f6f368e](https://github.com/yschimke/rc-players/commit/f6f368effb0ae71b6b8a22f91798aa073a30ecb4))
* **native:** apply the font axes and OpenType features a CoreText style carries ([#589](https://github.com/yschimke/rc-players/issues/589)) ([ed71b2c](https://github.com/yschimke/rc-players/commit/ed71b2c0576a95a1a2a8d761e5b3e5af0cec1ce5))


### Bug Fixes

* **compose:** apply paint font axes and named typefaces, bound the axis-instance cache ([#585](https://github.com/yschimke/rc-players/issues/585)) ([6dfc468](https://github.com/yschimke/rc-players/commit/6dfc468500bef0c0ae4e6e4a42948cdd90c53223))
* **native:** add the font-settings sources to the Apple sample builds ([#590](https://github.com/yschimke/rc-players/issues/590)) ([f831323](https://github.com/yschimke/rc-players/commit/f831323673946a455a3e1c6d71d052db4fae7c47))

## [2.1.4](https://github.com/yschimke/rc-players/compare/v2.1.3...v2.1.4) (2026-10-05)


### Bug Fixes

* **deps:** align vendored Android Compose with the CMP 1.12 floor ([#577](https://github.com/yschimke/rc-players/issues/577)) ([9f4bff0](https://github.com/yschimke/rc-players/commit/9f4bff00e29eac18d6d702f77a0e336472a47687))
* **deps:** update dependency ee.schimke.composeai:compose-preview-contracts-bom to v3.17.0 ([#578](https://github.com/yschimke/rc-players/issues/578)) ([7856758](https://github.com/yschimke/rc-players/commit/785675814c93838bb7cc577b673adbc23da6460c))
* **deps:** update dependency ee.schimke.composeai:compose-preview-daemon-bom to v3.14.0 ([#579](https://github.com/yschimke/rc-players/issues/579)) ([aeb86e4](https://github.com/yschimke/rc-players/commit/aeb86e4a17776753e54163722b57a6b4f02269cc))
* make historical conformance recorder patches portable ([#582](https://github.com/yschimke/rc-players/issues/582)) ([ad96e18](https://github.com/yschimke/rc-players/commit/ad96e18937e48c7a05281629be67e869ccf17d3d))

## [2.1.3](https://github.com/yschimke/rc-players/compare/v2.1.2...v2.1.3) (2026-10-03)


### Bug Fixes

* **deps:** compose-preview-daemon 3.13.2 ([#576](https://github.com/yschimke/rc-players/issues/576)) ([895f625](https://github.com/yschimke/rc-players/commit/895f6256f136182f58df06b9b0cbe4e4bee7fdbb))
* **embedded:** size CoreText to its lines as the core does ([#573](https://github.com/yschimke/rc-players/issues/573)) ([9e15b71](https://github.com/yschimke/rc-players/commit/9e15b71726dcc0e54b1add8fdd02dac80cf51338)), closes [#572](https://github.com/yschimke/rc-players/issues/572)

## [2.1.2](https://github.com/yschimke/rc-players/compare/v2.1.1...v2.1.2) (2026-10-03)


### Bug Fixes

* **build:** stop leaking the AndroidX Compose BOM; resolve common-io through the contracts BOM ([#569](https://github.com/yschimke/rc-players/issues/569)) ([f900402](https://github.com/yschimke/rc-players/commit/f9004024bb4f01b21a64812f37da0acde8e92de6))
* **deps:** compose-preview-daemon 3.13.1 ([#571](https://github.com/yschimke/rc-players/issues/571)) ([a4b8f63](https://github.com/yschimke/rc-players/commit/a4b8f63f212900b0fe3b6b51f91877bfcd56740f))

## [2.1.1](https://github.com/yschimke/rc-players/compare/v2.1.0...v2.1.1) (2026-10-03)


### Bug Fixes

* **player:** port the embedded player's upstream fixes since a12036836c ([#567](https://github.com/yschimke/rc-players/issues/567)) ([fef4328](https://github.com/yschimke/rc-players/commit/fef43285da388c93802b369c5e7a33635afc44c7))
* **player:** settle springs like AndroidX and stop idle frame requests ([#565](https://github.com/yschimke/rc-players/issues/565)) ([1dc342a](https://github.com/yschimke/rc-players/commit/1dc342aff977f5e155904ccccfbaeca29b640aaa))

## [2.1.0](https://github.com/yschimke/rc-players/compare/v2.0.4...v2.1.0) (2026-10-03)


### Features

* **release:** only republish the players a change can reach ([#560](https://github.com/yschimke/rc-players/issues/560)) ([e3e79db](https://github.com/yschimke/rc-players/commit/e3e79db35cfbc35c95db92ebca5c70888ed097ae))


### Bug Fixes

* **deps:** compose-preview-daemon 3.13.0 ([#564](https://github.com/yschimke/rc-players/issues/564)) ([86d45af](https://github.com/yschimke/rc-players/commit/86d45af642f00e57a46db0a009c65264d8363157))

## [2.0.4](https://github.com/yschimke/rc-players/compare/v2.0.3...v2.0.4) (2026-10-01)


### Bug Fixes

* draw text from RemoteDensity.Host captures at the host's density ([#559](https://github.com/yschimke/rc-players/issues/559)) ([5eb0d5a](https://github.com/yschimke/rc-players/commit/5eb0d5a017f924911851b9042382ad3d071191c8))
* **player:** centre and trim a text run's line height ([#556](https://github.com/yschimke/rc-players/issues/556)) ([9d7d2a0](https://github.com/yschimke/rc-players/commit/9d7d2a017ab4915222a71c9ed8dd3e6c564e77e9))

## [2.0.3](https://github.com/yschimke/rc-players/compare/v2.0.2...v2.0.3) (2026-09-30)


### Bug Fixes

* **embedded-player:** animate a spring-animated float from its target ([#553](https://github.com/yschimke/rc-players/issues/553)) ([cdc2298](https://github.com/yschimke/rc-players/commit/cdc2298c36afab459ecdaf02e9586709f9489592))
* **embedded:** fall back to the static Google face when an axis request has no variable file ([#550](https://github.com/yschimke/rc-players/issues/550)) ([9e0cc48](https://github.com/yschimke/rc-players/commit/9e0cc48a2f3b82ffe64d543b7e90f6ae65fba334))

## [2.0.2](https://github.com/yschimke/rc-players/compare/v2.0.1...v2.0.2) (2026-09-30)


### Bug Fixes

* **js-player:** emulate SRC blend inside the shape instead of Canvas2D copy ([#545](https://github.com/yschimke/rc-players/issues/545)) ([6eb0035](https://github.com/yschimke/rc-players/commit/6eb00358171baabd2ace9694a3cd21a5ff6d80da))
* **js-player:** lay documents out at their own density and scale dp sizes once ([#548](https://github.com/yschimke/rc-players/issues/548)) ([44dcd85](https://github.com/yschimke/rc-players/commit/44dcd85f3b678794ea3fc3adda4e0b9146e2a1c7))
* **wasm:** stop excluding ModifierGraphicsLayer from the cmp-wasm profile ([#547](https://github.com/yschimke/rc-players/issues/547)) ([8644d6e](https://github.com/yschimke/rc-players/commit/8644d6e64e65e70bd8c1a331642d2a37b939c5a3))

## [2.0.1](https://github.com/yschimke/rc-players/compare/v2.0.0...v2.0.1) (2026-09-30)


### Bug Fixes

* **deps:** update androidx ([#535](https://github.com/yschimke/rc-players/issues/535)) ([2a79417](https://github.com/yschimke/rc-players/commit/2a79417a8b86f442c08c7a9de2a2b4375409f090))
* **deps:** update androidx-compose to v1.12.1 ([#537](https://github.com/yschimke/rc-players/issues/537)) ([e2e55f7](https://github.com/yschimke/rc-players/commit/e2e55f749ae46510745a1a200f2d491a618c76cc))
* **deps:** update compose-preview-daemon ([#538](https://github.com/yschimke/rc-players/issues/538)) ([f580392](https://github.com/yschimke/rc-players/commit/f5803928fbc8ea124a71c933714c67a85eefabb1))
* **player:** keep a value an action wrote past the next frame's declaration ([#540](https://github.com/yschimke/rc-players/issues/540)) ([f11ef11](https://github.com/yschimke/rc-players/commit/f11ef11dca1426bde9e28654210dfd09a8559130))
* **rc-player:** update vendored TypeScript player to c2b2860b ([#539](https://github.com/yschimke/rc-players/issues/539)) ([a1f856b](https://github.com/yschimke/rc-players/commit/a1f856badfbcbbb53f2b224d957c97fcd58db3b4))
* **swift:** stale native updates, duplicate font downloads, VoiceOver tree swaps ([#531](https://github.com/yschimke/rc-players/issues/531)) ([79ee68b](https://github.com/yschimke/rc-players/commit/79ee68b4c32e59ea65c43b2f1f6e044ae07a031b))

## [2.0.0](https://github.com/yschimke/rc-players/compare/v1.75.0...v2.0.0) (2026-09-27)


### ⚠ BREAKING CHANGES

* ee.schimke.composeai:third-party-rc-embedded-player-jvm is no longer published. Consumers that need a JVM Remote Compose player should depend on rc-player-compose.

### Features

* **compose:** draw exact conics with Path.conicTo on Android 14+ ([#529](https://github.com/yschimke/rc-players/issues/529)) ([11c7226](https://github.com/yschimke/rc-players/commit/11c7226812a608f5d60ddb26602c976c86a5ba73))


### Bug Fixes

* apply every graphics-layer attribute Compose supports, and centre an unauthored origin ([#505](https://github.com/yschimke/rc-players/issues/505)) ([074dd50](https://github.com/yschimke/rc-players/commit/074dd5035138286d5e8aa9e315a99a095a97a121))
* **compose:** keep hidden content hidden and ROTATE unturned on exit ([#519](https://github.com/yschimke/rc-players/issues/519)) ([2f057dc](https://github.com/yschimke/rc-players/commit/2f057dc2d0f782061992f92dd6155b1bd4f96544))
* **compose:** round mixed baseline and fractional alignBy anchors once ([#528](https://github.com/yschimke/rc-players/issues/528)) ([7d0fee1](https://github.com/yschimke/rc-players/commit/7d0fee172cd8ab931c39f2fac2125791b562b55b))
* keep an animating CMP root at the origin, and animate visibility with AnimatedVisibility ([#514](https://github.com/yschimke/rc-players/issues/514)) ([abdc478](https://github.com/yschimke/rc-players/commit/abdc478a7c3bed4b7a997460e099a12ffa36750c))
* **release:** republish wasm-dist and js-dist when the code they package changes ([#513](https://github.com/yschimke/rc-players/issues/513)) ([447f190](https://github.com/yschimke/rc-players/commit/447f1909e5b89eb813b738bf03a338d4e02b3bc4)), closes [#512](https://github.com/yschimke/rc-players/issues/512)
* **release:** upload nothing to Maven Central when the publish plan is empty ([#516](https://github.com/yschimke/rc-players/issues/516)) ([990e24e](https://github.com/yschimke/rc-players/commit/990e24e5b10e888a25aa1a699e7e65d5a5aefac4))
* small fixes from [#284](https://github.com/yschimke/rc-players/issues/284) and [#445](https://github.com/yschimke/rc-players/issues/445) ([#530](https://github.com/yschimke/rc-players/issues/530)) ([06e6211](https://github.com/yschimke/rc-players/commit/06e6211975ef9aa7bdd4c2763f8aef5a7cd4c398))


### Code Refactoring

* converge on AndroidX: graphics layers, a re-vendored embedded player, and no JVM cut ([#508](https://github.com/yschimke/rc-players/issues/508)) ([b90f0ef](https://github.com/yschimke/rc-players/commit/b90f0efe9a108c60d065768ebd5baf6b79253d41))

## [1.75.0](https://github.com/yschimke/rc-players/compare/v1.74.0...v1.75.0) (2026-09-24)


### Features

* default Android system colours for the CMP player ([#497](https://github.com/yschimke/rc-players/issues/497)) ([c27b0aa](https://github.com/yschimke/rc-players/commit/c27b0aafaaea05e1c4b42b701a3bca6374144f42))


### Bug Fixes

* keep the host's modifier outermost when the CMP layout settles ([#500](https://github.com/yschimke/rc-players/issues/500)) ([0cd1adf](https://github.com/yschimke/rc-players/commit/0cd1adfe344bb4ece8c0b8d8cee28dd6dcf83251))
* keep the requested weight when the embedded lane varies a Google font ([#501](https://github.com/yschimke/rc-players/issues/501)) ([c48d2ab](https://github.com/yschimke/rc-players/commit/c48d2abee6a562fc021b333a52a3ca4de9d03f61))
* settle ComponentValue geometry before the CMP player's first frame ([#499](https://github.com/yschimke/rc-players/issues/499)) ([6cce939](https://github.com/yschimke/rc-players/commit/6cce9398d328265d0025549db5aebd24724d20d3))

## [1.74.0](https://github.com/yschimke/rc-players/compare/v1.73.0...v1.74.0) (2026-09-24)


### Features

* resolve google: fonts on Android from the shared font cache or GMS ([#495](https://github.com/yschimke/rc-players/issues/495)) ([e28eea7](https://github.com/yschimke/rc-players/commit/e28eea7fdd1fe058f4f395723c8e3c22959240af))
* **swift:** decode and run PARTICLE_COMPARE, EVENT_ACTION and RUN_ACTION ([#488](https://github.com/yschimke/rc-players/issues/488)) ([376eea8](https://github.com/yschimke/rc-players/commit/376eea8bcdd613dd06373c02b0b40937bdf1416d))
* **swift:** decode path expressions, tween-path draws and path matrices ([#489](https://github.com/yschimke/rc-players/issues/489)) ([ce5f109](https://github.com/yschimke/rc-players/commit/ce5f1090f04df50a59db04b45aa4973226fc401e))
* **swift:** draw into offscreen bitmaps with DrawToBitmap ([#486](https://github.com/yschimke/rc-players/issues/486)) ([84ed1a4](https://github.com/yschimke/rc-players/commit/84ed1a483ff3fcafd0dd35280eef00a8dce04cfa))
* **swift:** run LAYOUT_COMPUTE and accept MACRO_BLOCK outside calls ([#490](https://github.com/yschimke/rc-players/issues/490)) ([98d2032](https://github.com/yschimke/rc-players/commit/98d2032ddeefba3a7eb8760fdff6cd6d59396538))


### Bug Fixes

* **swift:** arrange a canvas without CanvasContent as a box ([#493](https://github.com/yschimke/rc-players/issues/493)) ([c68f29c](https://github.com/yschimke/rc-players/commit/c68f29c9a04db7545f92eb7cd84c56d870afdba5))
* **swift:** dereference tween path ids, empty equal trims, keep canvas-content fill layout, update only dynamic lists ([#492](https://github.com/yschimke/rc-players/issues/492)) ([aa65476](https://github.com/yschimke/rc-players/commit/aa6547638a0e304a31857e8a3722109ac96bb68b))
* **swift:** run the AppKit accessibility hit test on the main actor ([#494](https://github.com/yschimke/rc-players/issues/494)) ([79638f5](https://github.com/yschimke/rc-players/commit/79638f511aa6232d1c65dba3c491bec71c8fe9ac))
* **swift:** share offscreen targets per document and parse DrawToBitmap in captured bodies ([#491](https://github.com/yschimke/rc-players/issues/491)) ([593ffc1](https://github.com/yschimke/rc-players/commit/593ffc1ab8659d4f570d5ed35dfd4451f2533af8))

## [1.73.0](https://github.com/yschimke/rc-players/compare/v1.72.0...v1.73.0) (2026-09-24)


### Features

* add an Android target to the CMP player stack ([#475](https://github.com/yschimke/rc-players/issues/475)) ([d2d30e3](https://github.com/yschimke/rc-players/commit/d2d30e382ccbb916a92286484de82f71c927d866))
* build the native Swift player for visionOS, ship privacy manifests, and test the core on Linux ([#451](https://github.com/yschimke/rc-players/issues/451)) ([fec4ede](https://github.com/yschimke/rc-players/commit/fec4ede46683a597f552d7ca8778fa598a574cb9))
* canvas text uses the host's default face; RcDrawObserver for text-run probes ([#425](https://github.com/yschimke/rc-players/issues/425)) ([da805ec](https://github.com/yschimke/rc-players/commit/da805eca91ee5e7f94a4869b4d4126f8c98d830e))
* **compose:** layout changes animate by default, as in AndroidX ([#437](https://github.com/yschimke/rc-players/issues/437)) ([d208047](https://github.com/yschimke/rc-players/commit/d208047b0c1d6159f2934950da29dff972b6142a))
* decode the marquee modifier in the native Swift player ([#464](https://github.com/yschimke/rc-players/issues/464)) ([0cadf85](https://github.com/yschimke/rc-players/commit/0cadf852be6498d4f478257269327e4938fb0830))
* LocalRcAnimationClock, and a marquee timed as AndroidX times it ([#436](https://github.com/yschimke/rc-players/issues/436)) ([fa23773](https://github.com/yschimke/rc-players/commit/fa23773243dc65f5e77982798087edf9c03ea5bb))
* port embedded-player fixes — literal low ids, indirect draw ids, per-second frames ([#453](https://github.com/yschimke/rc-players/issues/453)) ([8ef85e5](https://github.com/yschimke/rc-players/commit/8ef85e5a4a15d329286fff99ea905e9d87c25afb))
* port the remaining embedded-player fixes — bitmap filtering and named-value overrides ([#470](https://github.com/yschimke/rc-players/issues/470)) ([3d6bfa8](https://github.com/yschimke/rc-players/commit/3d6bfa8c249c829f459c5027ec8d0d848d426fe1))
* **swift:** build the Swift package in the Swift 6 language mode ([#471](https://github.com/yschimke/rc-players/issues/471)) ([147b739](https://github.com/yschimke/rc-players/commit/147b739545e63f0df31f96e3b770889a246553e6))
* **swift:** CoreText autosize on the AppKit host ([#472](https://github.com/yschimke/rc-players/issues/472)) ([b27aa80](https://github.com/yschimke/rc-players/commit/b27aa801865093485b7b673c7213a5dcc74ce83c))
* **swift:** decode and run the remaining operations the conformance corpus exercises ([#428](https://github.com/yschimke/rc-players/issues/428)) ([b07924d](https://github.com/yschimke/rc-players/commit/b07924d0b92608592b9ead50e775cb56aa5d5d47))
* type native draw stroke cap, stroke join and path winding ([#466](https://github.com/yschimke/rc-players/issues/466)) ([816a63d](https://github.com/yschimke/rc-players/commit/816a63d58060c0adadb6bb490ae2e92bcac99bd3))


### Bug Fixes

* adaptive conic subdivision and SHA-256-keyed font files on Android ([#478](https://github.com/yschimke/rc-players/issues/478)) ([1f825e4](https://github.com/yschimke/rc-players/commit/1f825e4520f67d7bdb1a1add21a8499bc563b2e8))
* address review findings on the conformance rounds ([#448](https://github.com/yschimke/rc-players/issues/448)) ([1a80e1a](https://github.com/yschimke/rc-players/commit/1a80e1ac47710cf4d18dcbd54fcace8edd64a35a))
* **appkit:** measure CoreText components with TextKit ([#468](https://github.com/yschimke/rc-players/issues/468)) ([45290a5](https://github.com/yschimke/rc-players/commit/45290a5849e5eca02c1e52771b41d5dbe03872d3))
* clamp the remaining float-to-int conversions in the native core ([#439](https://github.com/yschimke/rc-players/issues/439)) ([8f8c8a4](https://github.com/yschimke/rc-players/commit/8f8c8a4165d459769fcdc04272384abfe53690c2))
* compare native canvas commands exactly instead of by hash ([#414](https://github.com/yschimke/rc-players/issues/414)) ([aac654a](https://github.com/yschimke/rc-players/commit/aac654a486793350b87eef0ce7a8b32120b764a4))
* **compose:** gone collapsible containers, and gradients on circles, ovals, lines and arcs ([#419](https://github.com/yschimke/rc-players/issues/419)) ([4853c0c](https://github.com/yschimke/rc-players/commit/4853c0cf184721c450f55fb97b3a4c569067f662))
* **compose:** size truncated and autosized CoreText by the closed-form Ahem model ([#440](https://github.com/yschimke/rc-players/issues/440)) ([8a4fcc7](https://github.com/yschimke/rc-players/commit/8a4fcc74efd74d2ff963ed3cb0619d9d3b503bcd))
* **conformance:** compare string expectations as strings ([#433](https://github.com/yschimke/rc-players/issues/433)) ([ea122c5](https://github.com/yschimke/rc-players/commit/ea122c5c7e84bcac05fff7680c436b5bcc456e4d))
* **conformance:** observe relation:anchor_runs on the native lane ([#473](https://github.com/yschimke/rc-players/issues/473)) ([c4685b2](https://github.com/yschimke/rc-players/commit/c4685b2d5a6a116f5abf50c0af3a5d3ef06bba3f))
* **conformance:** report float arrays and replayed host actions on the native lane ([#457](https://github.com/yschimke/rc-players/issues/457)) ([e2d29d9](https://github.com/yschimke/rc-players/commit/e2d29d9910860d6ce5b920941c6415f5c97bf103))
* correct AppKit native renderer canvas and conformance bugs ([#407](https://github.com/yschimke/rc-players/issues/407)) ([12076f2](https://github.com/yschimke/rc-players/commit/12076f2ace2c461526282e8a87463a00d51bc92c))
* fill a plain-NaN FILL box, and observe specs, lists, taps and host actions in the conformance lane ([#410](https://github.com/yschimke/rc-players/issues/410)) ([df1e0fa](https://github.com/yschimke/rc-players/commit/df1e0fa073bc441ff8c3b31b50b2d41881843273))
* five conformance findings for the CMP player, and a corpus pushback log ([#404](https://github.com/yschimke/rc-players/issues/404)) ([823d0ed](https://github.com/yschimke/rc-players/commit/823d0ed4ea925b208d939cc823da37aa3f05d11c))
* guard native renderers against document-driven crashes ([#447](https://github.com/yschimke/rc-players/issues/447)) ([78be5e0](https://github.com/yschimke/rc-players/commit/78be5e0a2bbd5da76713f37258b423393b825591))
* harden and speed up the native core decoder and frame resolution ([#450](https://github.com/yschimke/rc-players/issues/450)) ([0a3f317](https://github.com/yschimke/rc-players/commit/0a3f317a354cc952978cb4256a16fd6c901c9e31))
* keep automatic native density after an invalid configureHostDensity value ([#452](https://github.com/yschimke/rc-players/issues/452)) ([f209b02](https://github.com/yschimke/rc-players/commit/f209b026260cbb073ee54fdad95ef81dbc139ac7))
* keep host float-array overrides through dynamic-list replays; add FILTER_BITMAP evidence ([#476](https://github.com/yschimke/rc-players/issues/476)) ([8736225](https://github.com/yschimke/rc-players/commit/87362251022387a32e149fb23ae8170c730dc0fc))
* map AppKit text overflow and alignment through the shared text policy ([#429](https://github.com/yschimke/rc-players/issues/429)) ([a90c3a8](https://github.com/yschimke/rc-players/commit/a90c3a824b3a7371c21c6f7bcd009c030c11383f)), closes [#427](https://github.com/yschimke/rc-players/issues/427)
* map native graphics-layer attributes to their AndroidX ids ([#424](https://github.com/yschimke/rc-players/issues/424)) ([65ac66a](https://github.com/yschimke/rc-players/commit/65ac66ac3b1f377766ee088cc269a585776e7f92)), closes [#423](https://github.com/yschimke/rc-players/issues/423)
* refresh direct clock and calendar reads once a second ([#455](https://github.com/yschimke/rc-players/issues/455)) ([2c274eb](https://github.com/yschimke/rc-players/commit/2c274eb9f4acd1de79b405cef51d09d2d9e6f9be))
* register native player fonts from memory instead of temp files ([#403](https://github.com/yschimke/rc-players/issues/403)) ([92ef57a](https://github.com/yschimke/rc-players/commit/92ef57a971fdb10017cff89e431ded93a4558394))
* repair AndroidX state player runtime ([#394](https://github.com/yschimke/rc-players/issues/394)) ([ba47bcf](https://github.com/yschimke/rc-players/commit/ba47bcfd7f8a176d83a0da9a3c6a24dd99aa404b))
* size text to its lines, publish touch position, wrap StateLayout; trace branches ([#416](https://github.com/yschimke/rc-players/issues/416)) ([eb55b96](https://github.com/yschimke/rc-players/commit/eb55b96e0e3e92166be3b0355b609465f4883a9b))
* stop malformed documents crashing the native Swift core ([#405](https://github.com/yschimke/rc-players/issues/405)) ([734288c](https://github.com/yschimke/rc-players/commit/734288c84884c26f1458cfaf9654d68751ecb144))
* **swift:** AppKit canvas bitmap filtering and gradient shaders match the reference ([#459](https://github.com/yschimke/rc-players/issues/459)) ([af46d52](https://github.com/yschimke/rc-players/commit/af46d522b852227403f4d164f3884d2bd39b5fd5))
* **swift:** capture nested macro bodies without recursing ([#442](https://github.com/yschimke/rc-players/issues/442)) ([871624b](https://github.com/yschimke/rc-players/commit/871624bc58a58d2da7b38799b03350563d8264a1))
* **swift:** decode refused operations and name the full ops census ([#396](https://github.com/yschimke/rc-players/issues/396)) ([84c0ea7](https://github.com/yschimke/rc-players/commit/84c0ea70df65a259fdb00d1e6ad8d659f126792d))
* **swift:** format TEXT_FROM_FLOAT as AndroidX does ([#430](https://github.com/yschimke/rc-players/issues/430)) ([403ea72](https://github.com/yschimke/rc-players/commit/403ea7297839ec990455a74dd95597dff8288b27))
* **swift:** formatter traps, Java float spelling, and value evaluation order ([#438](https://github.com/yschimke/rc-players/issues/438)) ([18c84d0](https://github.com/yschimke/rc-players/commit/18c84d0833feaaae53e43105ee43c068a12c2508))
* **swift:** keep an unchanged NaN draw value from redrawing the canvas every frame ([#480](https://github.com/yschimke/rc-players/issues/480)) ([372db78](https://github.com/yschimke/rc-players/commit/372db787f47649dc18662ec7d6dafd3b2cf37572)), closes [#402](https://github.com/yschimke/rc-players/issues/402)
* **swift:** load documents with ClickArea and AlignBy modifiers ([#435](https://github.com/yschimke/rc-players/issues/435)) ([0265a88](https://github.com/yschimke/rc-players/commit/0265a88fdacc97529e6787301567403d30b521b6))
* **swift:** records match the reference for bindings, anchored text and glyph runs ([#456](https://github.com/yschimke/rc-players/issues/456)) ([ef24327](https://github.com/yschimke/rc-players/commit/ef24327be7730d446632b80c0b7e52973263f367))
* **swift:** refine AppKit bound geometry at the frame's own instant, once ([#484](https://github.com/yschimke/rc-players/issues/484)) ([4157ee6](https://github.com/yschimke/rc-players/commit/4157ee611da4af2d9118f185cd5c59bd9f614ff6)), closes [#483](https://github.com/yschimke/rc-players/issues/483)
* **swift:** trace nested conditionals with hierarchical paths ([#434](https://github.com/yschimke/rc-players/issues/434)) ([ee9ffe3](https://github.com/yschimke/rc-players/commit/ee9ffe37d8f854d74e718077fcb59175c57a2c29))
* **swift:** wire census, action order, theme and time-zone review findings ([#443](https://github.com/yschimke/rc-players/issues/443)) ([8fb57c9](https://github.com/yschimke/rc-players/commit/8fb57c9600a1cc1956ef3820a8323c07fe83348e))
* update the AppKit native renderer in place instead of rebuilding every frame ([#417](https://github.com/yschimke/rc-players/issues/417)) ([b8f99e1](https://github.com/yschimke/rc-players/commit/b8f99e17e7ef4faaf96fb4a18e208638d6602414))

## [1.72.0](https://github.com/yschimke/rc-players/compare/v1.71.0...v1.72.0) (2026-09-23)


### Features

* refresh AndroidX embedded player ([#382](https://github.com/yschimke/rc-players/issues/382)) ([69c095f](https://github.com/yschimke/rc-players/commit/69c095ff3b930b6df35e3197660a76fb89a21067))


### Bug Fixes

* **swift:** address AppKit player review findings ([#387](https://github.com/yschimke/rc-players/issues/387)) ([ec93350](https://github.com/yschimke/rc-players/commit/ec933507acdbafd2d14e94249e13c35517a5527d))
* **swift:** allow controller without Kotlin framework ([#389](https://github.com/yschimke/rc-players/issues/389)) ([2c90a28](https://github.com/yschimke/rc-players/commit/2c90a285ee3c63caf15d4c25d06b80d43bbfb9a2))
* **swift:** fall back to native macOS window host ([#391](https://github.com/yschimke/rc-players/issues/391)) ([4ca907e](https://github.com/yschimke/rc-players/commit/4ca907e61ca0a5e32c266acc1f0fb452193e9a83))
* **swift:** fall back to native UIKit player ([#392](https://github.com/yschimke/rc-players/issues/392)) ([a8d4d6b](https://github.com/yschimke/rc-players/commit/a8d4d6b4faad1057c14d4a057a58538fc16ec6bc))
* **swift:** preserve native AppKit event payloads ([#390](https://github.com/yschimke/rc-players/issues/390)) ([1fc217b](https://github.com/yschimke/rc-players/commit/1fc217b95f2718accdb4036b76811d6d32ee484f))
* **swift:** share native host configuration ([#388](https://github.com/yschimke/rc-players/issues/388)) ([5209896](https://github.com/yschimke/rc-players/commit/5209896388b54cef2b347a5b68fc23f1c2f631ef))
* **swift:** stabilize native interactive state ([#384](https://github.com/yschimke/rc-players/issues/384)) ([aa3454c](https://github.com/yschimke/rc-players/commit/aa3454c847ed6ebcac3268a00ed466487b776572))

## [1.71.0](https://github.com/yschimke/rc-players/compare/v1.70.0...v1.71.0) (2026-09-23)


### Features

* **swift:** expand basic LOOM macros ([#370](https://github.com/yschimke/rc-players/issues/370)) ([a38ba3e](https://github.com/yschimke/rc-players/commit/a38ba3ed191c98df6005b252cb90c5c7c9e3e375))


### Bug Fixes

* deduplicate nested shared elements ([#366](https://github.com/yschimke/rc-players/issues/366)) ([76194f1](https://github.com/yschimke/rc-players/commit/76194f128fe43300db22ffce2e74f3a46a539744))
* **swift:** accept compact float animation descriptors ([#369](https://github.com/yschimke/rc-players/issues/369)) ([c05f82f](https://github.com/yschimke/rc-players/commit/c05f82f3d1b731d3b334e23300f05ec2b05419e0))
* **swift:** execute conditional and canvas text operations ([#373](https://github.com/yschimke/rc-players/issues/373)) ([c8feadf](https://github.com/yschimke/rc-players/commit/c8feadf25d7cd3b87a4919f9585fa52b2f6f29a4))
* **swift:** expose animation spec initializer ([#379](https://github.com/yschimke/rc-players/issues/379)) ([897c702](https://github.com/yschimke/rc-players/commit/897c7022b044acf808bf4d3ab1d15f75c88ef158))
* **swift:** expose native host conformance probes ([#377](https://github.com/yschimke/rc-players/issues/377)) ([ec487ba](https://github.com/yschimke/rc-players/commit/ec487ba29cfdac70a397b3b3c3ce814f0a979746))
* **swift:** expose retained particle state to conformance ([#372](https://github.com/yschimke/rc-players/issues/372)) ([bbf793d](https://github.com/yschimke/rc-players/commit/bbf793dc20f3adbe03ec761ca26e4926ff6de774))
* **swift:** include split wire reader in Apple sample ([#367](https://github.com/yschimke/rc-players/issues/367)) ([5cc635a](https://github.com/yschimke/rc-players/commit/5cc635aa22f10d6bb37a23291c8ddb250afa7d10))
* **swift:** invalidate frames before gestures ([#371](https://github.com/yschimke/rc-players/issues/371)) ([a3af989](https://github.com/yschimke/rc-players/commit/a3af98950996c5903ffceec1352a33acbedee340))
* **swift:** preserve native text conformance semantics ([#374](https://github.com/yschimke/rc-players/issues/374)) ([ee18643](https://github.com/yschimke/rc-players/commit/ee1864392326d3d7c7a21112bc1dd8a83cc1dcf8))
* **swift:** render canvas lines and corner radii ([#380](https://github.com/yschimke/rc-players/issues/380)) ([80d47a6](https://github.com/yschimke/rc-players/commit/80d47a68d624f7799dd8762ed2fa55d3e948c236))
* **swift:** reuse UIKit text measurements ([#363](https://github.com/yschimke/rc-players/issues/363)) ([a9c59de](https://github.com/yschimke/rc-players/commit/a9c59de4d17f1204a99aa320a9e5d3292e67edc2))
* **swift:** simulate retained particle systems ([#368](https://github.com/yschimke/rc-players/issues/368)) ([36a7502](https://github.com/yschimke/rc-players/commit/36a750266284f17b2b3b3670e871c47a8600a4f6))
* **swift:** stabilize native frame resolution ([#376](https://github.com/yschimke/rc-players/issues/376)) ([9772556](https://github.com/yschimke/rc-players/commit/97725560ee2f4dae17351e81dda7e81d88c4465c))


### Performance Improvements

* **swift:** reuse static native frame work ([#365](https://github.com/yschimke/rc-players/issues/365)) ([317fad1](https://github.com/yschimke/rc-players/commit/317fad1cef97b958522508c8bf2f75a5d27827cc))

## [1.70.0](https://github.com/yschimke/rc-players/compare/v1.69.0...v1.70.0) (2026-09-22)


### Features

* support Apple system font families ([#328](https://github.com/yschimke/rc-players/issues/328)) ([5ad5112](https://github.com/yschimke/rc-players/commit/5ad51128cc5e1f390cc0d1ba64631ad4769a0178))
* support flexible Apple typography ([#335](https://github.com/yschimke/rc-players/issues/335)) ([c18b399](https://github.com/yschimke/rc-players/commit/c18b399450f763fbe96d991df00d714f62e2a192))


### Bug Fixes

* **deps:** update compose-preview-daemon to v3.8.3 ([#339](https://github.com/yschimke/rc-players/issues/339)) ([4c79350](https://github.com/yschimke/rc-players/commit/4c79350d3f201de61a3debd3e2b6bc915877bef0))
* **deps:** update dependency org.robolectric:robolectric to v4.17 ([#341](https://github.com/yschimke/rc-players/issues/341)) ([e25cf90](https://github.com/yschimke/rc-players/commit/e25cf90d9c0e435a8a968ab8215ced886bd50f50))
* make chart selection gesture reliable ([#330](https://github.com/yschimke/rc-players/issues/330)) ([d10e094](https://github.com/yschimke/rc-players/commit/d10e094eb2f73840c3207bdb711753ed1595419f))
* restore native UIKit boolean tints ([#332](https://github.com/yschimke/rc-players/issues/332)) ([a2e4d17](https://github.com/yschimke/rc-players/commit/a2e4d174182599a0680cd22c2b4336d9cc6412de))
* **swift:** synchronize sessions, fonts, and float animations ([#362](https://github.com/yschimke/rc-players/issues/362)) ([3cdbccc](https://github.com/yschimke/rc-players/commit/3cdbcccd90aa659172409cb9702e8da322052fdd))

## [1.69.0](https://github.com/yschimke/rc-players/compare/v1.68.0...v1.69.0) (2026-09-20)


### Features

* add second Remote Apple component tranche ([#325](https://github.com/yschimke/rc-players/issues/325)) ([c0dff78](https://github.com/yschimke/rc-players/commit/c0dff78151015e8bc58e75e61705748a467aa544))
* add SwiftUI comparison app ([#317](https://github.com/yschimke/rc-players/issues/317)) ([c80857b](https://github.com/yschimke/rc-players/commit/c80857bf81bdbc1e3bb728e82e1131fa3e03fe61))
* prototype Apple-styled Remote Compose components ([#313](https://github.com/yschimke/rc-players/issues/313)) ([b86264a](https://github.com/yschimke/rc-players/commit/b86264a4c1045267eed9f73b637fb29fce6b32fe))
* report native animation spec records ([#309](https://github.com/yschimke/rc-players/issues/309)) ([8ad1ce6](https://github.com/yschimke/rc-players/commit/8ad1ce69250e7fdc963833f972bfcf3f69ff95ca))
* report native path records ([#312](https://github.com/yschimke/rc-players/issues/312)) ([96d709b](https://github.com/yschimke/rc-players/commit/96d709b80025d46f8a3e9a8a36546c35ae540e54))
* report native semantics records ([#311](https://github.com/yschimke/rc-players/issues/311)) ([db2d0aa](https://github.com/yschimke/rc-players/commit/db2d0aa10cc9900fbb63203febe938ce6c9437bd))
* report native shader uniform records ([#316](https://github.com/yschimke/rc-players/issues/316)) ([0618862](https://github.com/yschimke/rc-players/commit/0618862f605007fc8116505747bd285ac9d43b82))
* showcase native Swift custom components ([#304](https://github.com/yschimke/rc-players/issues/304)) ([49a245a](https://github.com/yschimke/rc-players/commit/49a245afbd0b97e33dc11ad7c80fd54894cc48f6))


### Bug Fixes

* apply blend modes in native AppKit canvas ([#326](https://github.com/yschimke/rc-players/issues/326)) ([59eb5c0](https://github.com/yschimke/rc-players/commit/59eb5c03cbb186e62759a5de614f648e747640b9))
* compile Apple player benchmark harness ([#324](https://github.com/yschimke/rc-players/issues/324)) ([1b044d3](https://github.com/yschimke/rc-players/commit/1b044d3decff40a3eb0a964708ebeadeb8c60f2e))
* improve native interaction conformance ([#308](https://github.com/yschimke/rc-players/issues/308)) ([f0770e5](https://github.com/yschimke/rc-players/commit/f0770e5baa7dfd12a11aeeef48442ab26c2c6289))
* label native conformance channels ([#307](https://github.com/yschimke/rc-players/issues/307)) ([9ef7328](https://github.com/yschimke/rc-players/commit/9ef7328f13c2d188890fbf8eb23c62952f8276c1))
* preserve native float return overrides ([#306](https://github.com/yschimke/rc-players/issues/306)) ([7436b3a](https://github.com/yschimke/rc-players/commit/7436b3a1744d68339ea9878fe57f8252848db68b))
* preserve native semantics records ([#315](https://github.com/yschimke/rc-players/issues/315)) ([3fa9149](https://github.com/yschimke/rc-players/commit/3fa9149a5482dd3ea7471766ff3b5aa292547d51))
* render native border modifiers ([#320](https://github.com/yschimke/rc-players/issues/320)) ([fcdcef5](https://github.com/yschimke/rc-players/commit/fcdcef575097105ac8178db79d8c8e04edcafc11))
* stringify native path record keys ([#314](https://github.com/yschimke/rc-players/issues/314)) ([a3042ef](https://github.com/yschimke/rc-players/commit/a3042ef7cd3def11a366b168a4a3fd406cb3f437))

## [1.68.0](https://github.com/yschimke/rc-players/compare/v1.67.0...v1.68.0) (2026-09-19)


### Features

* answer the conformance corpus's scalar value probes natively ([#300](https://github.com/yschimke/rc-players/issues/300)) ([048302c](https://github.com/yschimke/rc-players/commit/048302cf404f6567ba81bf89656d1e30b1e4f835))
* collapse the children that do not fit in a collapsible container ([#288](https://github.com/yschimke/rc-players/issues/288)) ([52e8025](https://github.com/yschimke/rc-players/commit/52e8025e2aad89df763ae3f6db1d3263dd3b692a))
* drive native conformance timelines ([#302](https://github.com/yschimke/rc-players/issues/302)) ([f698111](https://github.com/yschimke/rc-players/commit/f6981117eebfbde549b666fc89a7c953b20b7cf3))
* honour a paint's image filter quality ([#287](https://github.com/yschimke/rc-players/issues/287)) ([ca54076](https://github.com/yschimke/rc-players/commit/ca54076a9e33a66f68c7d275935dedb2ae8bfa5e))
* load a document's calendar and time-of-day variables from the host clock ([#286](https://github.com/yschimke/rc-players/issues/286)) ([5c5b532](https://github.com/yschimke/rc-players/commit/5c5b5326506cfc99f99292a162d4bd0a61d3d1d5))
* report the native lane's laid-out tree to the conformance corpus ([#297](https://github.com/yschimke/rc-players/issues/297)) ([e5db57b](https://github.com/yschimke/rc-players/commit/e5db57bc887987a6e1b53bf44f69ba682e184c47))


### Bug Fixes

* a FitBox and a StateLayout own their children's geometry, and a scroll reports its offset ([#293](https://github.com/yschimke/rc-players/issues/293)) ([2b00fa2](https://github.com/yschimke/rc-players/commit/2b00fa2c00b845fcfaa335552cef2d1b63c1bf4f))
* apply a graphics layer to the component's whole rendering ([#289](https://github.com/yschimke/rc-players/issues/289)) ([463262c](https://github.com/yschimke/rc-players/commit/463262c854fa30bf73cbcf98af25fa2a195bf567))
* charge the retained gaps before distributing collapsible weights ([#290](https://github.com/yschimke/rc-players/issues/290)) ([ee7c55b](https://github.com/yschimke/rc-players/commit/ee7c55b303d4490479f2a58a37723c03d8773c5f))
* clip scroll content, and five more review findings on the layout changes ([#301](https://github.com/yschimke/rc-players/issues/301)) ([c5b7922](https://github.com/yschimke/rc-players/commit/c5b7922a3160ddc1796a51b398db5933d917cba9))
* distribute weight among collapsible layout children ([#285](https://github.com/yschimke/rc-players/issues/285)) ([353095e](https://github.com/yschimke/rc-players/commit/353095e75cb9ad38b7d9ab2c8942cd4308fb46ab))
* draw texture tiles through the CTM instead of a CGPattern ([#276](https://github.com/yschimke/rc-players/issues/276)) ([319d17b](https://github.com/yschimke/rc-players/commit/319d17bf5cd55ae113e48f984996b35b3dcda280))
* honour a text run's weight, and refine component geometry at the frame's time ([#270](https://github.com/yschimke/rc-players/issues/270)) ([4f18869](https://github.com/yschimke/rc-players/commit/4f188694f19680e675ea74d78f24f15813c3712b))
* keep a fill child's measurement bounded in the collapsible fit test ([#298](https://github.com/yschimke/rc-players/issues/298)) ([f32b4ae](https://github.com/yschimke/rc-players/commit/f32b4ae3a81d902b2f1d1834d4546d1a05391a74))
* lay out FitBox alternatives and scrolled containers ([#299](https://github.com/yschimke/rc-players/issues/299)) ([1d8a5b1](https://github.com/yschimke/rc-players/commit/1d8a5b18691b9a8e05d0b88d4f73bd25a6d76947))
* move the scroll position when a modifier is filtered out of the chain ([#296](https://github.com/yschimke/rc-players/issues/296)) ([3bd3c69](https://github.com/yschimke/rc-players/commit/3bd3c69f02b1a4de2d6a29d977022014af79d296))
* render the macro wire form and direct-child layout containers ([#279](https://github.com/yschimke/rc-players/issues/279)) ([9acfa39](https://github.com/yschimke/rc-players/commit/9acfa3906f8e97b3c94c08da44395f74f1a13aef))
* reserve a weighted flow child's minimum width while segmenting ([#295](https://github.com/yschimke/rc-players/issues/295)) ([7cd0a46](https://github.com/yschimke/rc-players/commit/7cd0a46d5694914680c3b46c7aa29e4dd06aebb9))
* scan a colour expression's words according to its mode ([#292](https://github.com/yschimke/rc-players/issues/292)) ([08f41e0](https://github.com/yschimke/rc-players/commit/08f41e012c97ce5684106fa67461a991c7cde3a8))
* scan every clock reference, including text-from-float conversions ([#291](https://github.com/yschimke/rc-players/issues/291)) ([e92bb0f](https://github.com/yschimke/rc-players/commit/e92bb0f66d9c48bfbdcebf7fb8fee007219af549))
* settle a fill's pre-layout estimate on its ancestor, and report coverage ([#277](https://github.com/yschimke/rc-players/issues/277)) ([6a43297](https://github.com/yschimke/rc-players/commit/6a43297ebbda9d8ac6eb7a253531eab0c056e2f1))
* StateLayout branches, weighted spacers and FlowLayout wrapping ([#294](https://github.com/yschimke/rc-players/issues/294)) ([4907793](https://github.com/yschimke/rc-players/commit/490779383cb1dd6a7621ba2cbad0b552b25ac139))
* tolerate a path tween whose sources are absent ([#280](https://github.com/yschimke/rc-players/issues/280)) ([ce21826](https://github.com/yschimke/rc-players/commit/ce21826dd75fc083e8552c6b185a91b8937ef4ea))

## [1.67.0](https://github.com/yschimke/rc-players/compare/v1.66.0...v1.67.0) (2026-09-19)


### Features

* ease graphics-layer values, as AndroidX's AnimatableValue does ([#266](https://github.com/yschimke/rc-players/issues/266)) ([93e6b65](https://github.com/yschimke/rc-players/commit/93e6b65e1f5cdb6af4da991bd89e54a2c94c0d88))
* honour the corpus's advisory checks, and score four players ([#258](https://github.com/yschimke/rc-players/issues/258)) ([935d416](https://github.com/yschimke/rc-players/commit/935d4163c6ddd9b1192cbf7e12f810ba92e00f78))
* let a host resolve component-value bindings from real geometry ([#254](https://github.com/yschimke/rc-players/issues/254)) ([5b5d8d2](https://github.com/yschimke/rc-players/commit/5b5d8d2ee9dfe10b98e539cf9c3dcfcbed9513c6))
* publish a per-player conformance site to GitHub Pages ([#252](https://github.com/yschimke/rc-players/issues/252)) ([72f9e69](https://github.com/yschimke/rc-players/commit/72f9e6956265856cd11a524aa62f0bf574e52053))
* refine component-value bindings from the geometry the host laid out ([#257](https://github.com/yschimke/rc-players/issues/257)) ([70fa694](https://github.com/yschimke/rc-players/commit/70fa6945c45788fa195d2fbdbf137d38377bc49c))
* score golds on the AndroidX reference lane ([#255](https://github.com/yschimke/rc-players/issues/255)) ([039c2b2](https://github.com/yschimke/rc-players/commit/039c2b2231dbf8f217d097c7ecea069dfbaaaf29))
* vendor RcPlayerInspector and its composition-local seam ([#269](https://github.com/yschimke/rc-players/issues/269)) ([cd14467](https://github.com/yschimke/rc-players/commit/cd1446789ae5b6ef6196e42bb46fe984ff33ea62))


### Bug Fixes

* apply a texture shader's matrix and tile modes ([#271](https://github.com/yschimke/rc-players/issues/271)) ([2346399](https://github.com/yschimke/rc-players/commit/2346399afc929bad8fe45070690221bddc4c7c70))
* let the outer size modifier of a chain decide a component's size ([#262](https://github.com/yschimke/rc-players/issues/262)) ([40374ad](https://github.com/yschimke/rc-players/commit/40374ad66b07dc432ddca1f32c359d1862703b5b))
* measure a component layout never sized from the area it was flattened into ([#259](https://github.com/yschimke/rc-players/issues/259)) ([6933661](https://github.com/yschimke/rc-players/commit/693366161ab2f562c0b34741e74e7917696d1ddf))
* pin the KMP player modules to a Java 17 toolchain ([#272](https://github.com/yschimke/rc-players/issues/272)) ([206a634](https://github.com/yschimke/rc-players/commit/206a63452a306dffc672bdd7cffbbe3f2ad8b81d))
* publish the raster evidence the audit report was missing ([#267](https://github.com/yschimke/rc-players/issues/267)) ([72e92bf](https://github.com/yschimke/rc-players/commit/72e92bf0a87ad693281432f9711777c0d8689a1a))
* publish the raster frames under the names the audit generator reads ([#261](https://github.com/yschimke/rc-players/issues/261)) ([cf240e3](https://github.com/yschimke/rc-players/commit/cf240e301725daa69a33670d2d259085ab877e4d))
* record the CMP player's real version in a conformance run ([#260](https://github.com/yschimke/rc-players/issues/260)) ([3a8aa03](https://github.com/yschimke/rc-players/commit/3a8aa030b417a4a3c9f68f7b7e72047ad015a40b))
* resolve widthIn/heightIn bounds as dp, and apply them while measuring ([#264](https://github.com/yschimke/rc-players/issues/264)) ([0d7d661](https://github.com/yschimke/rc-players/commit/0d7d66134c464cad6df8cfca459301eff7c7f5bf))
* vendor the androidx embedded player's correctness fixes through ad58914fb ([#268](https://github.com/yschimke/rc-players/issues/268)) ([b8292b9](https://github.com/yschimke/rc-players/commit/b8292b93b13409c5449864eb0531becd15f358fb))

## [1.66.0](https://github.com/yschimke/rc-players/compare/v1.65.0...v1.66.0) (2026-09-17)


### Features

* apply the offset, z-index and visibility modifiers ([#231](https://github.com/yschimke/rc-players/issues/231)) ([78a2f4a](https://github.com/yschimke/rc-players/commit/78a2f4ab60bed38cfc9b444be228338248fa8c59))
* decode animation specs, touch expressions and root content descriptions ([#233](https://github.com/yschimke/rc-players/issues/233)) ([478adab](https://github.com/yschimke/rc-players/commit/478adabc780f6f2e6564b19c8382e157552f8893))
* decode nine more layout containers and modifiers ([#230](https://github.com/yschimke/rc-players/issues/230)) ([e841b30](https://github.com/yschimke/rc-players/commit/e841b3052b879b68b08e4fd5f6d68d6f69d263f4))
* decode the collapsible layout family (opcodes 233, 230, 235) ([#227](https://github.com/yschimke/rc-players/issues/227)) ([0205c8d](https://github.com/yschimke/rc-players/commit/0205c8da8f5b31b0e141344d58801f313f82928e))
* decode the particle operations (opcodes 161 and 163) ([#235](https://github.com/yschimke/rc-players/issues/235)) ([ded55ea](https://github.com/yschimke/rc-players/commit/ded55ea2ed73c0b0f04c724323ac95f606de1691))
* publish conformance reports to a browsable branch ([#236](https://github.com/yschimke/rc-players/issues/236)) ([49b1d23](https://github.com/yschimke/rc-players/commit/49b1d2367f2ab0213fa2b96fe6f13566880ddb54))
* score the native lane in the conformance report ([#237](https://github.com/yschimke/rc-players/issues/237)) ([e8bb898](https://github.com/yschimke/rc-players/commit/e8bb898d3cbfd593587053baad023555e2ea2d32))
* score the native Swift core and AppKit renderer against the conformance corpus ([#223](https://github.com/yschimke/rc-players/issues/223)) ([b51aa60](https://github.com/yschimke/rc-players/commit/b51aa601d693ae7c735143ca70ee35fc860d77ba))


### Bug Fixes

* **build:** fail the release when the publish plan names a module this build does not have ([#221](https://github.com/yschimke/rc-players/issues/221)) ([9a4e4ab](https://github.com/yschimke/rc-players/commit/9a4e4abc3e2c87f1a9b8ccd6ff1e1ead3a977712))
* centre the graphics-layer transform origin until AndroidX settles the default ([#239](https://github.com/yschimke/rc-players/issues/239)) ([45fab7e](https://github.com/yschimke/rc-players/commit/45fab7e8c6251696838880f2cf8aeccb7252d1a5))
* **deps:** update compose-preview-contracts to v2.20.0 ([#246](https://github.com/yschimke/rc-players/issues/246)) ([c700f8d](https://github.com/yschimke/rc-players/commit/c700f8d4b8f0aac9a46e88acdc90c7e0bec278d5))
* **deps:** update compose-preview-daemon ([#247](https://github.com/yschimke/rc-players/issues/247)) ([7a7cb6b](https://github.com/yschimke/rc-players/commit/7a7cb6bd4b1f14388710bd84c70196e36151bc0d))
* **deps:** update dependency com.android.tools.build:gradle to v9.4.0 ([#248](https://github.com/yschimke/rc-players/issues/248)) ([069bc24](https://github.com/yschimke/rc-players/commit/069bc245eb4ce56cc80fb318ad411e5cc934949d))
* **deps:** update dependency com.squareup.okio:okio to v3.18.2 ([#242](https://github.com/yschimke/rc-players/issues/242)) ([2550388](https://github.com/yschimke/rc-players/commit/2550388340ff6d16b5b3ac4b91ed00eb42c0ee17))
* **deps:** update kotlin to v2.4.20 ([#243](https://github.com/yschimke/rc-players/issues/243)) ([8785bfa](https://github.com/yschimke/rc-players/commit/8785bfa1a9a1dc1a240bedca9fd9801be24c452d))
* drop the AppKit sample's stale node shims ([#240](https://github.com/yschimke/rc-players/issues/240)) ([8f065e6](https://github.com/yschimke/rc-players/commit/8f065e6d8808ba1285d02b72bb3ecf7220c276bd))

## [1.65.0](https://github.com/yschimke/rc-players/compare/v1.64.0...v1.65.0) (2026-09-17)


### Features

* take the CMP player to strict parity with the vendored TypeScript player ([#210](https://github.com/yschimke/rc-players/issues/210)) ([655d9db](https://github.com/yschimke/rc-players/commit/655d9dbf5fbff31ecb6eb153859ab48ed585cd42))


### Bug Fixes

* **ci:** make the release actually compute its publish plan, and survive macOS bash ([#211](https://github.com/yschimke/rc-players/issues/211)) ([b648b39](https://github.com/yschimke/rc-players/commit/b648b39e0dcfcd770a669c3097e2beb58f8817e7))

## [1.64.0](https://github.com/yschimke/rc-players/compare/v1.63.0...v1.64.0) (2026-09-17)


### Features

* **build:** publish a BOM, and only the players a release changes ([#196](https://github.com/yschimke/rc-players/issues/196)) ([78d94ab](https://github.com/yschimke/rc-players/commit/78d94abe440ac2d9a7392b41496e98e7bc68aa78))
* gate native density and harden the native Swift core ([#148](https://github.com/yschimke/rc-players/issues/148)) ([57b3779](https://github.com/yschimke/rc-players/commit/57b37795382e2f614e36e942e24725c660a2a803))
* have the corpus lane say where it is while it runs ([#170](https://github.com/yschimke/rc-players/issues/170)) ([6d11893](https://github.com/yschimke/rc-players/commit/6d118932b7c5d838d4f6ab942100dac87eb322a0))
* implement COLOR_THEME so theme-systemthemeswatches renders ([#201](https://github.com/yschimke/rc-players/issues/201)) ([21ff6e6](https://github.com/yschimke/rc-players/commit/21ff6e69bd5520d84fbc02b0423760b6cfd711ab))
* implement MODIFIER_CLIP_RECT so edgebutton renders ([#195](https://github.com/yschimke/rc-players/issues/195)) ([28d7c34](https://github.com/yschimke/rc-players/commit/28d7c34fe6dfc859a7df81f2f779cf3066d80a8e))
* implement MODIFIER_GRAPHICS_LAYER's 2D attributes ([#200](https://github.com/yschimke/rc-players/issues/200)) ([2ea6b0e](https://github.com/yschimke/rc-players/commit/2ea6b0eeaced0b5d3fd369d98d1f9b9bdbf2cec2))
* implement the value change actions (opcodes 227 and 212) ([#197](https://github.com/yschimke/rc-players/issues/197)) ([7746770](https://github.com/yschimke/rc-players/commit/7746770cffa7a0b77aea0f3345cde08a6bb92699))
* make the corpus lane report why it declines and where it stops ([#168](https://github.com/yschimke/rc-players/issues/168)) ([77c047f](https://github.com/yschimke/rc-players/commit/77c047f36347aa52c317e4df8909f8af4952a1b4))
* observe the player's layout tree and add the AndroidX reference lane ([#181](https://github.com/yschimke/rc-players/issues/181)) ([a6961c4](https://github.com/yschimke/rc-players/commit/a6961c4a19d06351582bc22ce166573791e04ef4))
* resolve dynamic float words in the native Swift core ([#156](https://github.com/yschimke/rc-players/issues/156)) ([a80591a](https://github.com/yschimke/rc-players/commit/a80591addf6047748e2267ae4777e4bfc879a4f2))
* score one document per component instead of all 701 ([#171](https://github.com/yschimke/rc-players/issues/171)) ([e0ad65d](https://github.com/yschimke/rc-players/commit/e0ad65d9b9c6e1eb17836c969e1e52892f63bc7f))
* score the CMP player against the AndroidX conformance corpus ([#173](https://github.com/yschimke/rc-players/issues/173)) ([603c3f4](https://github.com/yschimke/rc-players/commit/603c3f48ed106eb028013d733d298c3f70a7a6c2))
* score the native player against the catalog corpus ([#161](https://github.com/yschimke/rc-players/issues/161)) ([2d968c4](https://github.com/yschimke/rc-players/commit/2d968c4a3e82c7eb62fd7dfad011ae88a9615df6))


### Bug Fixes

* assemble the lane's framework for it, and sweep what the link leaks ([#180](https://github.com/yschimke/rc-players/issues/180)) ([edb051a](https://github.com/yschimke/rc-players/commit/edb051a2ca792ff4104aca6f0f0153265b01ccc9))
* bound the corpus lane by stalls instead of total runtime ([#166](https://github.com/yschimke/rc-players/issues/166)) ([93c3808](https://github.com/yschimke/rc-players/commit/93c38084c386614bda44ee9c14c573916db960f4))
* **build:** read the publish baseline from Maven Central, not from git ([#205](https://github.com/yschimke/rc-players/issues/205)) ([42c35b4](https://github.com/yschimke/rc-players/commit/42c35b43ece8015f8da6aa4919a4c352b00f2484))
* cap the corpus lane's share of the job, not just its stalls ([#169](https://github.com/yschimke/rc-players/issues/169)) ([dc1039e](https://github.com/yschimke/rc-players/commit/dc1039eb03d63ec65d20f5b609ac4a63941384b4))
* carry paint gradients through to the renderer instead of dropping them ([#187](https://github.com/yschimke/rc-players/issues/187)) ([0d483eb](https://github.com/yschimke/rc-players/commit/0d483ebb1fd6655242de12e73fe09d83e622c1c8))
* commit the catalog corpus instead of fetching it in CI ([#167](https://github.com/yschimke/rc-players/issues/167)) ([4e17ab4](https://github.com/yschimke/rc-players/commit/4e17ab4327d60f29fcbb4f7896047004adc0f639))
* let a component value binding fall back instead of rejecting the document ([#189](https://github.com/yschimke/rc-players/issues/189)) ([ca57693](https://github.com/yschimke/rc-players/commit/ca57693924bb7329d040bf8bdb65b56c76a3c794))
* load the density built-ins in the CMP and Swift players ([#151](https://github.com/yschimke/rc-players/issues/151)) ([c2988fa](https://github.com/yschimke/rc-players/commit/c2988fabe4f3991342d70c54ffbf9a182f65d29a))
* make the catalog corpus fetch work, and clear two silent script errors ([#165](https://github.com/yschimke/rc-players/issues/165)) ([4d18cef](https://github.com/yschimke/rc-players/commit/4d18cef3b307198446afcd2f8db36c87ed72d77a))
* make the corpus lane's declines group and read as declines ([#175](https://github.com/yschimke/rc-players/issues/175)) ([56b7ca9](https://github.com/yschimke/rc-players/commit/56b7ca99bd35687025c08439ff1bb5c709dafae1))
* stop evaluating a float expression's animation words as expression tokens ([#190](https://github.com/yschimke/rc-players/issues/190)) ([7259805](https://github.com/yschimke/rc-players/commit/72598053eedc2c1dca7e6cf3391648b4d45ba30c))
* stop rejecting whole documents over an unrecognised accessibility role ([#188](https://github.com/yschimke/rc-players/issues/188)) ([20bf075](https://github.com/yschimke/rc-players/commit/20bf0751fd4e3346240111987b10e9da7d85b20c))
* surface NativeSwiftCoreError's own message through localizedDescription ([#159](https://github.com/yschimke/rc-players/issues/159)) ([d145b89](https://github.com/yschimke/rc-players/commit/d145b892c00991d0f639628e249736c539315a38))
* unbreak scripts/agent-gradle.sh on macOS ([#174](https://github.com/yschimke/rc-players/issues/174)) ([b99a2f0](https://github.com/yschimke/rc-players/commit/b99a2f04d9b3a06eadad67cf9e946ed982c757a0))
* use the component's bounds when either dimension of its background is stale ([#186](https://github.com/yschimke/rc-players/issues/186)) ([adb75a5](https://github.com/yschimke/rc-players/commit/adb75a57e2d2a408a460ed4717b34fa31ad074af))


### Performance Improvements

* stop paying ten seconds for every document the player declines ([#172](https://github.com/yschimke/rc-players/issues/172)) ([adc10c4](https://github.com/yschimke/rc-players/commit/adc10c432a88abac70e8a4cc2fb213a881321894))

## [1.63.0](https://github.com/yschimke/rc-players/compare/v1.62.0...v1.63.0) (2026-09-15)


### Features

* enable Google Fonts in macOS player ([#147](https://github.com/yschimke/rc-players/issues/147)) ([ac591da](https://github.com/yschimke/rc-players/commit/ac591dac12c39be739a5039a932fc7488980c602))
* support Google Fonts in Apple players ([#146](https://github.com/yschimke/rc-players/issues/146)) ([e809f93](https://github.com/yschimke/rc-players/commit/e809f93b237e5c95333dc7b3a3d6472a8353b3e4))


### Bug Fixes

* improve native Swift rendering correctness ([#144](https://github.com/yschimke/rc-players/issues/144)) ([f9ee8dd](https://github.com/yschimke/rc-players/commit/f9ee8dd5d0dc689a052795e3d1fd75f9f7a8aeb6))

## [1.62.0](https://github.com/yschimke/rc-players/compare/v1.61.1...v1.62.0) (2026-09-15)


### Features

* add bounded native UIKit resources ([#122](https://github.com/yschimke/rc-players/issues/122)) ([216a08a](https://github.com/yschimke/rc-players/commit/216a08a58166704929046c1da83bf038ea12948c))
* add macOS native compatibility safety policy ([#134](https://github.com/yschimke/rc-players/issues/134)) ([7c3322e](https://github.com/yschimke/rc-players/commit/7c3322e0f8937946581c84cd1c4be558c0d59034))
* add native compatibility policies ([#117](https://github.com/yschimke/rc-players/issues/117)) ([0fee8bb](https://github.com/yschimke/rc-players/commit/0fee8bb8821bc15bfb1abf0ae2a25285c62d3a99))
* add native Swift custom components ([#135](https://github.com/yschimke/rc-players/issues/135)) ([aa33c4c](https://github.com/yschimke/rc-players/commit/aa33c4cdae426c00f25cafe58dd9927d87a5bf5a))
* add native Swift gesture events ([#140](https://github.com/yschimke/rc-players/issues/140)) ([da02cc9](https://github.com/yschimke/rc-players/commit/da02cc96f953c8107bf1b1940f4aa62c09fa3a07))
* add native UIKit player ([#130](https://github.com/yschimke/rc-players/issues/130)) ([bbdb408](https://github.com/yschimke/rc-players/commit/bbdb40861a2ea354c258a328cf93d0467955f7e1))
* add native UIKit player proof of concept ([#113](https://github.com/yschimke/rc-players/issues/113)) ([f5ab226](https://github.com/yschimke/rc-players/commit/f5ab2263dcef030f3ecd7596f497f9949c3474da))
* complete native UIKit static drawing core ([#120](https://github.com/yschimke/rc-players/issues/120)) ([bfe7ee7](https://github.com/yschimke/rc-players/commit/bfe7ee76ba235ce1a3f414fd85482b0dcc64658c))
* complete native UIKit static layout core ([#119](https://github.com/yschimke/rc-players/issues/119)) ([a967571](https://github.com/yschimke/rc-players/commit/a96757189ed003a8740e59e2648d0d90c8408612))
* complete native UIKit static text core ([#121](https://github.com/yschimke/rc-players/issues/121)) ([b1bdf74](https://github.com/yschimke/rc-players/commit/b1bdf74f423ce55f64992ef3b67631e5c5072cb7))
* drive macOS animation and events ([#133](https://github.com/yschimke/rc-players/issues/133)) ([f4b625d](https://github.com/yschimke/rc-players/commit/f4b625d35ac1b5a096a8f941d05fafe60aa0d0b7))
* make native AppKit player pure Swift ([#139](https://github.com/yschimke/rc-players/issues/139)) ([e156b1a](https://github.com/yschimke/rc-players/commit/e156b1a6c81356e7403de62ecc499a577b8eee2f))
* make native UIKit player pure Swift ([#137](https://github.com/yschimke/rc-players/issues/137)) ([17cdcb4](https://github.com/yschimke/rc-players/commit/17cdcb4b125b03173b2dcbfbb6c530e5e6b9bf77))
* publish macOS desktop player ([#132](https://github.com/yschimke/rc-players/issues/132)) ([d4faf6e](https://github.com/yschimke/rc-players/commit/d4faf6e10342f73b0eb7691731d20a09f63e0e01))
* publish native UIKit player package ([#116](https://github.com/yschimke/rc-players/issues/116)) ([b5786f3](https://github.com/yschimke/rc-players/commit/b5786f309952cedffe29d37ba7297d626a11be40))
* render native Swift image buttons ([#142](https://github.com/yschimke/rc-players/issues/142)) ([ad9bce5](https://github.com/yschimke/rc-players/commit/ad9bce517aabeca84aeec1c6c8b7b86e956e4288))
* render native Swift progress fixtures ([#141](https://github.com/yschimke/rc-players/issues/141)) ([edb6085](https://github.com/yschimke/rc-players/commit/edb608588e8bd558f18fec9a8c982cbacf8a06f1))
* start pure Swift native player core ([#136](https://github.com/yschimke/rc-players/issues/136)) ([e10e691](https://github.com/yschimke/rc-players/commit/e10e691ef71ef0efa100e79c2c94abb375416068))


### Bug Fixes

* compare and correct native UIKit rendering ([#131](https://github.com/yschimke/rc-players/issues/131)) ([2ff9401](https://github.com/yschimke/rc-players/commit/2ff9401e160948b73f13f0999cdde54032f6a5f3))
* complete native strict diagnostics ([#118](https://github.com/yschimke/rc-players/issues/118)) ([54a61cd](https://github.com/yschimke/rc-players/commit/54a61cdf86838f96b6ebf7792ba76ab10c335787))
* configure fonts for lane A/B renders ([#111](https://github.com/yschimke/rc-players/issues/111)) ([2a3d3bf](https://github.com/yschimke/rc-players/commit/2a3d3bfc9e86946f32cf07e8e2e2c2889848df37))
* **deps:** bring the composeai pins up to the lines they consume ([#103](https://github.com/yschimke/rc-players/issues/103)) ([900c4d9](https://github.com/yschimke/rc-players/commit/900c4d92d78558683b498877a04ec9036a9b0715))
* **deps:** pin dependencies ([#106](https://github.com/yschimke/rc-players/issues/106)) ([2a15ee9](https://github.com/yschimke/rc-players/commit/2a15ee9a317f54581469e4bca86518f4600e42c3))
* **deps:** update androidx to v2.0.2 ([#108](https://github.com/yschimke/rc-players/issues/108)) ([ce6a71a](https://github.com/yschimke/rc-players/commit/ce6a71a77e0bc947452c190dc0f091c379d7b096))
* **deps:** update androidx-compose ([#109](https://github.com/yschimke/rc-players/issues/109)) ([1da5d51](https://github.com/yschimke/rc-players/commit/1da5d511d3f2b3d72312224945019a3faa79558a))
* **deps:** update compose-preview-daemon to v3.4.5 ([#110](https://github.com/yschimke/rc-players/issues/110)) ([2d7dc95](https://github.com/yschimke/rc-players/commit/2d7dc95f20c81ab3c3fa33069bfc17cb8de7a8ab))
* **player:** align layout values with AndroidX alpha19 ([#112](https://github.com/yschimke/rc-players/issues/112)) ([f9f7a5d](https://github.com/yschimke/rc-players/commit/f9f7a5da788dc89900cb0b02664c24a777c88b3d))

## [1.61.1](https://github.com/yschimke/rc-players/compare/v1.61.0...v1.61.1) (2026-09-12)


### Bug Fixes

* **player:** preserve layout modifier values ([#102](https://github.com/yschimke/rc-players/issues/102)) ([06b5b35](https://github.com/yschimke/rc-players/commit/06b5b353a6501cebdde0bc6c5b89c94c921efc6d))
* **rc-embedded:** preserve dynamic dimension constraints ([#99](https://github.com/yschimke/rc-players/issues/99)) ([559ae4a](https://github.com/yschimke/rc-players/commit/559ae4a30e1fb7111dd77ff92338a779762fb61d))

## [1.61.0](https://github.com/yschimke/rc-players/compare/v1.60.2...v1.61.0) (2026-09-11)


### Features

* **apple:** improve Swift player integration ([#96](https://github.com/yschimke/rc-players/issues/96)) ([928eca9](https://github.com/yschimke/rc-players/commit/928eca9f8b0d286d7d0c5ad983e87989f16cdfbb))


### Bug Fixes

* **player:** expose float results to integer expressions ([#94](https://github.com/yschimke/rc-players/issues/94)) ([e99d94b](https://github.com/yschimke/rc-players/commit/e99d94bb8ed4f82786d43ce7a8b9d5ae5b871507))
* **player:** render empty Boxes emitted by AndroidX JSON ([#92](https://github.com/yschimke/rc-players/issues/92)) ([7b25f43](https://github.com/yschimke/rc-players/commit/7b25f4382f2d673f0703c386df0193fc6c3eaa4b))

## [1.60.2](https://github.com/yschimke/rc-players/compare/v1.60.1...v1.60.2) (2026-09-10)


### Bug Fixes

* **compose:** stop reporting as renderable two documents that crash the draw ([#86](https://github.com/yschimke/rc-players/issues/86)) ([da3ba8e](https://github.com/yschimke/rc-players/commit/da3ba8ed406b377eacb9e7d87ea7773d05f9feca))
* **protocol:** give a particle system that reads the clock the frames it needs ([#85](https://github.com/yschimke/rc-players/issues/85)) ([349b5ed](https://github.com/yschimke/rc-players/commit/349b5ed3a7d71e7fee7bbec3607ba27c9943f09a))
* **rc-embedded-jvm:** keep the renderers' previously published JVM arities ([#83](https://github.com/yschimke/rc-players/issues/83)) ([193b378](https://github.com/yschimke/rc-players/commit/193b37886c371dd5056dfb0220db5ca9bb851731))

## [1.60.1](https://github.com/yschimke/rc-players/compare/v1.60.0...v1.60.1) (2026-09-09)


### Bug Fixes

* **embedded:** lay out a nested FitBox, and let the epoch second move ([#79](https://github.com/yschimke/rc-players/issues/79)) ([4986464](https://github.com/yschimke/rc-players/commit/4986464a74ca24d3e44a04e2749e5aec290c6f48))

## [1.60.0](https://github.com/yschimke/rc-players/compare/v1.59.4...v1.60.0) (2026-09-08)


### Features

* add Apple Remote Compose player app ([#63](https://github.com/yschimke/rc-players/issues/63)) ([4224c80](https://github.com/yschimke/rc-players/commit/4224c80dc92ec74868a270a70e65a965fcf0cc6e))
* add Swift-native Apple player API ([#68](https://github.com/yschimke/rc-players/issues/68)) ([92e9bce](https://github.com/yschimke/rc-players/commit/92e9bce41a1ae9a15e5941e8a535c1d32f3a610b))
* add transparent Apple player background ([#70](https://github.com/yschimke/rc-players/issues/70)) ([69b75fb](https://github.com/yschimke/rc-players/commit/69b75fb44773359ad7b95d4fca178e0cdc2e83c6))
* implement remaining CMP player operations ([#73](https://github.com/yschimke/rc-players/issues/73)) ([39b075f](https://github.com/yschimke/rc-players/commit/39b075f6a45fa09c56386a58209fb0c3291f4fcf))
* publish native macOS player ([#64](https://github.com/yschimke/rc-players/issues/64)) ([3f1eff1](https://github.com/yschimke/rc-players/commit/3f1eff1233675493dc3600aa9c1c503eaf5fcf49))


### Bug Fixes

* **compose:** stop double-applying the host font scale to text ([#76](https://github.com/yschimke/rc-players/issues/76)) ([bd23b32](https://github.com/yschimke/rc-players/commit/bd23b328fc224f44dffcedd9bc8c71cd227bc84f)), closes [#75](https://github.com/yschimke/rc-players/issues/75)
* sync vendored embedded player with AndroidX ([#74](https://github.com/yschimke/rc-players/issues/74)) ([75d80e5](https://github.com/yschimke/rc-players/commit/75d80e54e56dfcc674570196a3e4dcd911417252))

## [1.59.4](https://github.com/yschimke/rc-players/compare/v1.59.3...v1.59.4) (2026-09-08)


### Bug Fixes

* seed the density built-ins after initializeContext ([#61](https://github.com/yschimke/rc-players/issues/61)) ([097f36a](https://github.com/yschimke/rc-players/commit/097f36a5497f00c968f0d6ee67d48c81a8b7a157))

## [1.59.3](https://github.com/yschimke/rc-players/compare/v1.59.2...v1.59.3) (2026-09-07)


### Bug Fixes

* register bitmaps declared in a component's canvas stream ([#56](https://github.com/yschimke/rc-players/issues/56)) ([03ad1c3](https://github.com/yschimke/rc-players/commit/03ad1c3b145f07667b54180b825fbd334fb39f51))
* resolve a NaN-boxed paint float instead of reading it as a literal ([#53](https://github.com/yschimke/rc-players/issues/53)) ([c9da24c](https://github.com/yschimke/rc-players/commit/c9da24cb611cb1ef92332c7d5814ed8bb2b64e0b))
* vendor Inter, the one branded family the manifest was missing ([#58](https://github.com/yschimke/rc-players/issues/58)) ([daa6562](https://github.com/yschimke/rc-players/commit/daa6562114e90d7aa1bc3decf334ebf0223c8c6f))

## [1.59.2](https://github.com/yschimke/rc-players/compare/v1.59.1...v1.59.2) (2026-09-07)


### Bug Fixes

* draw a disabled label at all, and read letter spacing as an em multiple ([#51](https://github.com/yschimke/rc-players/issues/51)) ([508004d](https://github.com/yschimke/rc-players/commit/508004d6a85d00a9bf002a636dedd3ef4a3a791a))
* let a derived colour reach the text that names it ([#48](https://github.com/yschimke/rc-players/issues/48)) ([fc829f5](https://github.com/yschimke/rc-players/commit/fc829f56afc7470af62dbfc51455bcfd1c5511ba))

## [1.59.1](https://github.com/yschimke/rc-players/compare/v1.59.0...v1.59.1) (2026-09-06)


### Bug Fixes

* **release:** publish the Swift package as a tag, and rewrite the right url ([#43](https://github.com/yschimke/rc-players/issues/43)) ([c05450f](https://github.com/yschimke/rc-players/commit/c05450feb49118ce2729e7e7aee0a9de2da15074))

## [1.59.0](https://github.com/yschimke/rc-players/compare/v1.58.1...v1.59.0) (2026-09-06)


### ⚠ BREAKING CHANGES

* `RcTypefaceLoader.typeface` and `RcFontFaces.family` take `RcFontVariations?` instead of `FontVariation.Settings?`. A host implementing `RcTypefaceLoader` updates its override; from Swift the selectors become `typeface(family:variations:)` and `family(variations:)`. Callers that passed no variations are unaffected.

### Features

* give font variations the player's own type ([#39](https://github.com/yschimke/rc-players/issues/39)) ([7805a58](https://github.com/yschimke/rc-players/commit/7805a58c007578c2ed0c6ddacecdf770cf2a484b))

## [1.58.1](https://github.com/yschimke/rc-players/compare/v1.58.0...v1.58.1) (2026-09-06)


### Bug Fixes

* **ci:** re-enable the iOS XCFramework build by sizing the linking JVM ([#37](https://github.com/yschimke/rc-players/issues/37)) ([8854ba6](https://github.com/yschimke/rc-players/commit/8854ba6efa480b0014bfa815821909a89c9a15e6))

## [1.58.0](https://github.com/yschimke/rc-players/compare/v1.57.0...v1.58.0) (2026-09-06)


### Features

* **compose:** add a lenient playback mode to the CMP player ([#32](https://github.com/yschimke/rc-players/issues/32)) ([4335c7c](https://github.com/yschimke/rc-players/commit/4335c7c0a661458d6841468b60515f4a1add175e))
* **compose:** draw text on a circle (op 57) ([#34](https://github.com/yschimke/rc-players/issues/34)) ([c42804e](https://github.com/yschimke/rc-players/commit/c42804e932846baa2cdf097b3c94350f21db83ba))
* vendor Horologist's Lottie → Remote Compose compiler ([#35](https://github.com/yschimke/rc-players/issues/35)) ([36e4f32](https://github.com/yschimke/rc-players/commit/36e4f32ad55afdd1d7d2c67eca9d679d08c8fc82))

## [1.57.0](https://github.com/yschimke/rc-players/compare/v1.56.1...v1.57.0) (2026-09-04)


### Features

* **compose:** animate StateLayout and FitBox alternatives, with shared elements ([#28](https://github.com/yschimke/rc-players/issues/28)) ([fb9efdb](https://github.com/yschimke/rc-players/commit/fb9efdb6522ec56bac9067696293fd78b691d5df))
* **compose:** draw SupportSpannableString, and demo the host half of a custom component ([#31](https://github.com/yschimke/rc-players/issues/31)) ([13f75dd](https://github.com/yschimke/rc-players/commit/13f75dd7b699b753e588c690cd76ad4dfd4f01ad))


### Bug Fixes

* **rc-embedded:** enable the AndroidX embedded player in its render harness ([#30](https://github.com/yschimke/rc-players/issues/30)) ([9d565fe](https://github.com/yschimke/rc-players/commit/9d565fe49a5782e7515b62691a45f349d96846a2))

## [1.56.1](https://github.com/yschimke/rc-players/compare/v1.56.0...v1.56.1) (2026-09-02)


### Bug Fixes

* **compose:** honor FILTER_BITMAP so an image container painter draws ([#26](https://github.com/yschimke/rc-players/issues/26)) ([e4190c7](https://github.com/yschimke/rc-players/commit/e4190c7140b4a055140b1428ff2aea97630a23aa))

## [1.56.0](https://github.com/yschimke/rc-players/compare/v1.55.1...v1.56.0) (2026-09-01)


### Features

* **compose:** support host custom components ([#23](https://github.com/yschimke/rc-players/issues/23)) ([f76a078](https://github.com/yschimke/rc-players/commit/f76a0784c2f1932c91eb3be02c34ef0cb5523382))

## [1.55.1](https://github.com/yschimke/rc-players/compare/v1.55.0...v1.55.1) (2026-09-01)


### Bug Fixes

* render image-background documents in browser players ([#21](https://github.com/yschimke/rc-players/issues/21)) ([b02aa07](https://github.com/yschimke/rc-players/commit/b02aa075b431908146eaac8c1796fe3df65ce8c5))

## [1.55.0](https://github.com/yschimke/rc-players/compare/v1.54.0...v1.55.0) (2026-08-30)


### Features

* consume the wire contracts instead of building them ([#4771](https://github.com/yschimke/rc-players/issues/4771)) ([565752c](https://github.com/yschimke/rc-players/commit/565752cd4c59a5b7271ef704e6ec7ab47acabcc5))
* decode alpha16 modifier draw content ([#3245](https://github.com/yschimke/rc-players/issues/3245)) ([e9e175c](https://github.com/yschimke/rc-players/commit/e9e175c12dcf1dac8a6d65d3f294f9d9af16e3fb))
* **design-catalog-remote-m3:** declare Roboto Flex and Google Sans Flex typeface themes ([#3516](https://github.com/yschimke/rc-players/issues/3516)) ([3d79d45](https://github.com/yschimke/rc-players/commit/3d79d45ceaaaf714d82bc6ce7bedf19bac898cb8))
* **figma-svg:** export a node's own imperative draw by re-invoking it offscreen ([#2944](https://github.com/yschimke/rc-players/issues/2944)) ([50004f3](https://github.com/yschimke/rc-players/commit/50004f365af78aa611e3a69612239ff62c906a58))
* **fonts:** fetch a family's real variable font file, not a baked instance ([#3339](https://github.com/yschimke/rc-players/issues/3339)) ([fe0c309](https://github.com/yschimke/rc-players/commit/fe0c309b72c63a961baf518dbc7feb7f2faed591))
* implement alpha16 ComponentValue in CMP player ([#3244](https://github.com/yschimke/rc-players/issues/3244)) ([d8912bc](https://github.com/yschimke/rc-players/commit/d8912bc3d976b07deeb15db396d665d0f646ad88))
* publish the two artifacts the CLI consumes ([0a2aa20](https://github.com/yschimke/rc-players/commit/0a2aa20646982c5afe5392291f5b6b4a6bd602a5))
* **rc-compare:** compare both AndroidX embedded players ([#4490](https://github.com/yschimke/rc-players/issues/4490)) ([a0523d3](https://github.com/yschimke/rc-players/commit/a0523d3c9ee06eac68c653ede12ca99e6240ec74))
* **rc-embedded-jvm:** add JvmRemoteContext with a skiko bitmap decode ([#3012](https://github.com/yschimke/rc-players/issues/3012)) ([ac788ce](https://github.com/yschimke/rc-players/commit/ac788ce99a433febc98b6cbb8776f24b7f318943))
* **rc-embedded-jvm:** render Remote Compose documents to PNG on the desktop JVM ([#3025](https://github.com/yschimke/rc-players/issues/3025)) ([492b495](https://github.com/yschimke/rc-players/commit/492b49542500f2aeaae24f7725c2c2b280af9fa1))
* **rc-embedded:** implement the canvas text seam's jvm half over skiko ([#2982](https://github.com/yschimke/rc-players/issues/2982)) ([a69f795](https://github.com/yschimke/rc-players/commit/a69f7951b08359756b010d8b41f87b52a07ccdf4))
* **rc-embedded:** run the player's value layer on the desktop JVM ([#2943](https://github.com/yschimke/rc-players/issues/2943)) ([761e5af](https://github.com/yschimke/rc-players/commit/761e5af4ea2c1a5b980135a8a8c20a247781a09c))
* **rc-embedded:** vendor AndroidX's embedded RC player as a third rc-compare lane ([#2929](https://github.com/yschimke/rc-players/issues/2929)) ([9f91f4d](https://github.com/yschimke/rc-players/commit/9f91f4d16e60389150542a033b18df9169ec3047))
* **rc-js-player:** implement FontData opcode 189 ([#3656](https://github.com/yschimke/rc-players/issues/3656)) ([394ad76](https://github.com/yschimke/rc-players/commit/394ad764067fc90546b36706c9c5ef41cd60ed91))
* **rc-metrics:** text-metric fixtures that draw the player's own metrics as guide lines ([#3599](https://github.com/yschimke/rc-players/issues/3599)) ([001d554](https://github.com/yschimke/rc-players/commit/001d55434d53dcea29cdfc1f7511030edb13565b))
* **rc-player-compose:** resolve the default face by name and apply font axes ([#3334](https://github.com/yschimke/rc-players/issues/3334)) ([df08d91](https://github.com/yschimke/rc-players/commit/df08d91c39ed79df3dce8c903580690b5d12d5ac))
* **rc-player-jvm:** apply a document's font-variation axes ([#3336](https://github.com/yschimke/rc-players/issues/3336)) ([bebdb0f](https://github.com/yschimke/rc-players/commit/bebdb0fed5ead410840088b850aab4ec9c3fbbb7))
* **rc-player-jvm:** download google: font families for the cmp-jvm lane ([#3327](https://github.com/yschimke/rc-players/issues/3327)) ([4204ef0](https://github.com/yschimke/rc-players/commit/4204ef01c60985010f010aff6edd3d64027972ba))
* **rc-player:** apply a document's font-variation axes in the js lane ([#3348](https://github.com/yschimke/rc-players/issues/3348)) ([558e1ad](https://github.com/yschimke/rc-players/commit/558e1ade97b38b65857ba57fcc2a5ef6f1ad1a46))
* **rc-player:** distribute the Wasm player as a consumable npm bundle ([#4194](https://github.com/yschimke/rc-players/issues/4194)) ([c4db398](https://github.com/yschimke/rc-players/commit/c4db3983dce0ad65d93e9e9e453796178ddd9efa))
* **rc-player:** implement extended CoreText properties ([#3667](https://github.com/yschimke/rc-players/issues/3667)) ([e2f8d2a](https://github.com/yschimke/rc-players/commit/e2f8d2a62ddf99c2d1d912cfa01e87d7d232826a))
* **rc-player:** read a document's override surface from its own operations ([#3947](https://github.com/yschimke/rc-players/issues/3947)) ([948fde4](https://github.com/yschimke/rc-players/commit/948fde408a21cf6617c6e08744cc019a0785abfb))
* **rc-player:** render canvas-operations draw blocks (opcode 173) ([#2740](https://github.com/yschimke/rc-players/issues/2740)) ([0dcd00a](https://github.com/yschimke/rc-players/commit/0dcd00a89ffd8bd8032f2e2834dce9be2f8da34d))
* **rc-player:** render Remote Compose with the renderer's own typefaces ([#2908](https://github.com/yschimke/rc-players/issues/2908)) ([ae99bec](https://github.com/yschimke/rc-players/commit/ae99becbc092ec193375c1aba6a9746028a23f6b))
* **rc-player:** replace the host font map with an RcTypefaceLoader interface ([#4178](https://github.com/yschimke/rc-players/issues/4178)) ([1133950](https://github.com/yschimke/rc-players/commit/1133950f396c16db16cf48de1c6b57464e99b981))
* **rc-player:** resolve named font families and serve them from Google Fonts ([#2919](https://github.com/yschimke/rc-players/issues/2919)) ([ccebc6b](https://github.com/yschimke/rc-players/commit/ccebc6bce0a2fbb6ce63c3f91d01e843eb4787a3))
* **rc-player:** ship a real default RcTypefaceLoader and move manifest loading into shared code ([#4185](https://github.com/yschimke/rc-players/issues/4185)) ([7bf4fae](https://github.com/yschimke/rc-players/commit/7bf4fae781abb5c4d5774ac3ee6526f54324f16e))
* **rc-player:** ship the iOS player as an XCFramework consumable from Swift ([#4193](https://github.com/yschimke/rc-players/issues/4193)) ([81593cd](https://github.com/yschimke/rc-players/commit/81593cdcb6f1d09816ee357889d379cf2da2670e))
* **rc-player:** support state layout operation ([#3634](https://github.com/yschimke/rc-players/issues/3634)) ([aacc04d](https://github.com/yschimke/rc-players/commit/aacc04d864d13eaeed4f6f1659b99a0fad5fe713))
* **rc-player:** trace the CMP players with androidx.tracing 2 and profile four documents ([#3341](https://github.com/yschimke/rc-players/issues/3341)) ([7f54d80](https://github.com/yschimke/rc-players/commit/7f54d80f7b09f95254aa6a7873e37a0bf0dbbfcb))
* **rc:** Add CMP Wasm Remote Compose player ([#3201](https://github.com/yschimke/rc-players/issues/3201)) ([581695a](https://github.com/yschimke/rc-players/commit/581695a3c73004fc346ac102a867d898e2f4f42d))
* **rc:** default to the embedded player, not the AOSP view player ([#4455](https://github.com/yschimke/rc-players/issues/4455)) ([f5cf9c6](https://github.com/yschimke/rc-players/commit/f5cf9c6f55ebb40eaa8282fab80f7be2dc5e8012))
* **remotecompose:** add animated Material 3 previews ([#3146](https://github.com/yschimke/rc-players/issues/3146)) ([25f1ce6](https://github.com/yschimke/rc-players/commit/25f1ce6c92c7e5c8c20084eb1ae5a3ad8625a1f0))
* **remotecompose:** serve google: font families to the view player ([#3335](https://github.com/yschimke/rc-players/issues/3335)) ([eff12b6](https://github.com/yschimke/rc-players/commit/eff12b6e2399e77d8b10232dccb0d10cf0c5474b))
* **serve:** apply rc.* knob seeds in the cmp-jvm render ([#3035](https://github.com/yschimke/rc-players/issues/3035)) ([1b0d14e](https://github.com/yschimke/rc-players/commit/1b0d14e51c62859748bf33bc6f82c70a49a8f719))
* **serve:** in-browser Remote Compose canvas render lane (+ rename .rcdoc → .rc) ([#2720](https://github.com/yschimke/rc-players/issues/2720)) ([64fa745](https://github.com/yschimke/rc-players/commit/64fa745d6f586426d0c7464c63279781f1e92c0a))
* stand up the players as a build of their own ([d92ac53](https://github.com/yschimke/rc-players/commit/d92ac53c596a4bce8f3149916f7bb5bd5ea15f15))


### Bug Fixes

* address missed Codex review findings ([#3683](https://github.com/yschimke/rc-players/issues/3683)) ([193ff57](https://github.com/yschimke/rc-players/commit/193ff5789e3669f22ab8ca20b88e8328b868c91b))
* address missed review feedback ([#3954](https://github.com/yschimke/rc-players/issues/3954)) ([989027b](https://github.com/yschimke/rc-players/commit/989027bb479c896b1af7c6b12f9b775b5af26c5e))
* address recent Codex review findings ([#3649](https://github.com/yschimke/rc-players/issues/3649)) ([a55e87a](https://github.com/yschimke/rc-players/commit/a55e87a991eefcf2a246ea477afc30726aeddd0d))
* Address recent review feedback ([#4075](https://github.com/yschimke/rc-players/issues/4075)) ([2989cad](https://github.com/yschimke/rc-players/commit/2989cadc8329db014ed4c01b60babf9e097761ac))
* **build:** restore JVM checks ([#4038](https://github.com/yschimke/rc-players/issues/4038)) ([538ebe8](https://github.com/yschimke/rc-players/commit/538ebe84e85ff486201eeb9dcd34cd0841e209df))
* **build:** stop publishing the vendored embedded player, and record its package collision ([#4217](https://github.com/yschimke/rc-players/issues/4217)) ([9305e2d](https://github.com/yschimke/rc-players/commit/9305e2de38c828c04d2a5ea51b61e93b61779650))
* **ci:** bound the changelog with last-release-sha, not bootstrap-sha ([#18](https://github.com/yschimke/rc-players/issues/18)) ([12053eb](https://github.com/yschimke/rc-players/commit/12053ebfc31606b08d47d6edaa40c1ccf5dd26db))
* **ci:** grant the release call the permissions it needs ([#13](https://github.com/yschimke/rc-players/issues/13)) ([0ad6dee](https://github.com/yschimke/rc-players/commit/0ad6dee1deadb7b31171f2c5df289e83bdc93f3e))
* **ci:** make release-please cut a tagged release from this repo's own history ([#16](https://github.com/yschimke/rc-players/issues/16)) ([a0f63b3](https://github.com/yschimke/rc-players/commit/a0f63b32dadfa38f5bc37df4221f14dac387f606))
* **ci:** report missing publishing credentials by name, not as a 401 ([#12](https://github.com/yschimke/rc-players/issues/12)) ([4cab6a1](https://github.com/yschimke/rc-players/commit/4cab6a1cddb0b52d85bc586ae9ac4a1785d10a17))
* continue the published version line, and publish the JS player bundle ([1c40628](https://github.com/yschimke/rc-players/commit/1c40628841e0bf6cad9bf4f64449b3154441a9f5))
* **deps:** bump Compose Multiplatform to 1.11.1 so serve can render 1.11 catalogs ([#3462](https://github.com/yschimke/rc-players/issues/3462)) ([46dbdd9](https://github.com/yschimke/rc-players/commit/46dbdd90f1d53b5cbbaf98a246d9ef5c8ac6374b))
* **deps:** move Remote Compose back to released coordinates ([#4538](https://github.com/yschimke/rc-players/issues/4538)) ([8a029a6](https://github.com/yschimke/rc-players/commit/8a029a60527eab24a10599c43373a3d798c5a6e6))
* **deps:** update gradle minor/patch ([#3134](https://github.com/yschimke/rc-players/issues/3134)) ([854c6e4](https://github.com/yschimke/rc-players/commit/854c6e4822061d760acd1a42d203ac8de0888ef4))
* **deps:** update gradle minor/patch ([#3859](https://github.com/yschimke/rc-players/issues/3859)) ([49e7adf](https://github.com/yschimke/rc-players/commit/49e7adf0cdce462fc6d5d680f4fc78d96bbe2447))
* **design-artifacts:** unblock the remote-m3 CMP/Wasm parity gate ([#3476](https://github.com/yschimke/rc-players/issues/3476)) ([234d7e3](https://github.com/yschimke/rc-players/commit/234d7e31f334f98c4d58222caef877b8a45c3f33))
* export structural SVG from RC-JVM ([#3253](https://github.com/yschimke/rc-players/issues/3253)) ([3745a44](https://github.com/yschimke/rc-players/commit/3745a44ec052758ace1733c808023f07a8ba1788))
* **figma-svg:** read FontFamily.Default as an unstated family ([#3319](https://github.com/yschimke/rc-players/issues/3319)) ([a2b2cca](https://github.com/yschimke/rc-players/commit/a2b2cca6d45d79ec6361b84a213412b0196a46f7))
* green up the four CI failures on main ([#3688](https://github.com/yschimke/rc-players/issues/3688)) ([71e1f0c](https://github.com/yschimke/rc-players/commit/71e1f0c89852d780d205ad0b6372fe69268f50b8))
* **parity:** pin the CMP/Wasm parity lane's wall clock ([#4462](https://github.com/yschimke/rc-players/issues/4462)) ([cc949ad](https://github.com/yschimke/rc-players/commit/cc949ad4993a5343814de2f687cee9af7fa82701))
* raise the version floor to 1.54.0 ([ae3a6fc](https://github.com/yschimke/rc-players/commit/ae3a6fc98bee34b34eaa55f8a40a1c53aea5b053))
* **rc-compare:** honor document generation density ([#3621](https://github.com/yschimke/rc-players/issues/3621)) ([47a96d7](https://github.com/yschimke/rc-players/commit/47a96d721153b049cc689461e4f8b06bd718069c))
* **rc-compare:** render external image placeholders ([#3625](https://github.com/yschimke/rc-players/issues/3625)) ([ddc20cc](https://github.com/yschimke/rc-players/commit/ddc20ccbc361ad172067740717b4655bd1ab1aa1))
* **rc-compare:** report CMP/Wasm pixel parity, guard regressions on the PR ([#3492](https://github.com/yschimke/rc-players/issues/3492)) ([001da45](https://github.com/yschimke/rc-players/commit/001da455b716327042206bc1f8dc99d65bc4dd17))
* **rc-compare:** stop scoring a blank CMP/Wasm capture as a parity number ([#3597](https://github.com/yschimke/rc-players/issues/3597)) ([0243c7a](https://github.com/yschimke/rc-players/commit/0243c7a58dc8ef426fe35d4bb81de0f8ff07ab8a))
* **rc-compare:** uncap the compositor frame rate so short viewports are not scored as slow ([#3459](https://github.com/yschimke/rc-players/issues/3459)) ([4de0ad0](https://github.com/yschimke/rc-players/commit/4de0ad03cac54b2e9be07ecab67bb7a83688006b))
* **rc-embedded-player:** clip inside layout modifiers, not outside them ([#4008](https://github.com/yschimke/rc-players/issues/4008)) ([74962d5](https://github.com/yschimke/rc-players/commit/74962d50f3ad58bd70f11b953822629a73176066))
* **rc-embedded-player:** evaluate paint-channel ops so dynamic colours resolve ([#3977](https://github.com/yschimke/rc-players/issues/3977)) ([ff61d9c](https://github.com/yschimke/rc-players/commit/ff61d9c15ac9e0b3d7c95f6a942e4f40ba080813))
* **rc-embedded-player:** isolate bitmap decode failures ([#4000](https://github.com/yschimke/rc-players/issues/4000)) ([2d25c1b](https://github.com/yschimke/rc-players/commit/2d25c1b4618c28c8267cbb3ef7df5f9c96246ea7)), closes [#3993](https://github.com/yschimke/rc-players/issues/3993)
* **rc-embedded-player:** let the composition reach idle, drop dead autoUpdate ([#2945](https://github.com/yschimke/rc-players/issues/2945)) ([f5daede](https://github.com/yschimke/rc-players/commit/f5daede66facf78652ac1343d9399f53c577d372))
* **rc-embedded-player:** let the graph read measured component sizes ([#3995](https://github.com/yschimke/rc-players/issues/3995)) ([5858161](https://github.com/yschimke/rc-players/commit/58581610c757edc2da82e975dcfe9e7d79d8f2ad))
* **rc-embedded-player:** skip nested bitmap setup ([#4020](https://github.com/yschimke/rc-players/issues/4020)) ([41b3def](https://github.com/yschimke/rc-players/commit/41b3def2929be91284bc52989d61bfd575548563))
* **rc-embedded:** density-scale literal clip-corner radii ([#3032](https://github.com/yschimke/rc-players/issues/3032)) ([c0c5267](https://github.com/yschimke/rc-players/commit/c0c5267e652b1cdbb65b8134447aa00aacd61996))
* **rc-embedded:** draw component chrome once, not twice ([#3037](https://github.com/yschimke/rc-players/issues/3037)) ([42c7605](https://github.com/yschimke/rc-players/commit/42c7605fd89dcaa957d4f26c8896a62aac8c2468))
* **rc-embedded:** let both embedded lanes parse URL-encoded bitmaps ([#3598](https://github.com/yschimke/rc-players/issues/3598)) ([dc90cdc](https://github.com/yschimke/rc-players/commit/dc90cdc3cef5aa5e598a2ede31ed26805fab2181))
* **rc-embedded:** match rounded clip density ([#3162](https://github.com/yschimke/rc-players/issues/3162)) ([7c850cb](https://github.com/yschimke/rc-players/commit/7c850cb5c78932799493fb82bf05d0a328af0671))
* **rc-embedded:** resolve a gradient's bound colour-id stop in the embedded player ([#3019](https://github.com/yschimke/rc-players/issues/3019)) ([b126786](https://github.com/yschimke/rc-players/commit/b1267866a1da95b8ae1924e4bb76faaf53f7131c))
* **rc-embedded:** stop the guard certifying a file that can't move yet ([#2936](https://github.com/yschimke/rc-players/issues/2936)) ([5ae2945](https://github.com/yschimke/rc-players/commit/5ae2945cdece0249709b55f5568c204813a33f04))
* **rc-harness:** validate manifest-complete A/B runs ([#4036](https://github.com/yschimke/rc-players/issues/4036)) ([d467918](https://github.com/yschimke/rc-players/commit/d46791883a315baab53ee8954cf6e22de2c53dfd))
* **rc-js-player:** request a second document's axis, and re-measure for it ([#4180](https://github.com/yschimke/rc-players/issues/4180)) ([88b3406](https://github.com/yschimke/rc-players/commit/88b3406a74dcb7c298078a30478992bc63118aa5))
* **rc-player:** align AndroidX operation semantics ([#3636](https://github.com/yschimke/rc-players/issues/3636)) ([d3ca7ef](https://github.com/yschimke/rc-players/commit/d3ca7ef3583052467ccbb8a526fa292248c08aa7))
* **rc-player:** align text measurement across players ([#3653](https://github.com/yschimke/rc-players/issues/3653)) ([7a608ae](https://github.com/yschimke/rc-players/commit/7a608ae0eabf692283ceb82174900009558f8ed5))
* **rc-player:** capture Remote Compose docs in Dp behavior + stamp generation density ([#2760](https://github.com/yschimke/rc-players/issues/2760)) ([4ce9088](https://github.com/yschimke/rc-players/commit/4ce908873b32d7ba1af84cdef4cdf20c8a6049f9))
* **rc-player:** evaluate content-state operations declared at the document root ([#4221](https://github.com/yschimke/rc-players/issues/4221)) ([f11f151](https://github.com/yschimke/rc-players/commit/f11f1517ff3cb278a598468eef5022def02810ea))
* **rc-player:** evaluate layout modifier colors ([#3623](https://github.com/yschimke/rc-players/issues/3623)) ([9392b74](https://github.com/yschimke/rc-players/commit/9392b742d6915e4b0ef070678f58f64acc605f1a))
* **rc-player:** follow a replaced named-value holder, and rebuild semantics on invalidation ([#4213](https://github.com/yschimke/rc-players/issues/4213)) ([109b259](https://github.com/yschimke/rc-players/commit/109b2593ad7ef981217d0c3543dd1e925c4e3ed2))
* **rc-player:** honour the size a component was asked for in the JS player ([#3474](https://github.com/yschimke/rc-players/issues/3474)) ([6827fea](https://github.com/yschimke/rc-players/commit/6827fea7e4964bf21a9934ce058e9fb952e860f9))
* **rc-player:** implement TEXT_LOOKUP_INT and fix integer-expression ids ([#3427](https://github.com/yschimke/rc-players/issues/3427)) ([86c780f](https://github.com/yschimke/rc-players/commit/86c780ffe9e6aa7f9aafbf7896fec0d31804bca2))
* **rc-player:** instance font axes on the variable file in the view lane ([#3503](https://github.com/yschimke/rc-players/issues/3503)) ([6b209b4](https://github.com/yschimke/rc-players/commit/6b209b4a73bb1a8b5723b5d17e5eaef4f13a9469))
* **rc-player:** keep canvas decorations outside padding ([#3648](https://github.com/yschimke/rc-players/issues/3648)) ([4e3a5d1](https://github.com/yschimke/rc-players/commit/4e3a5d1e5a81d6c9ae41d18da66f8056d6b714cf))
* **rc-player:** load the player-supplied system variables every frame ([#4267](https://github.com/yschimke/rc-players/issues/4267)) ([0bcdedc](https://github.com/yschimke/rc-players/commit/0bcdedce07a327e801e705472f33d3146d2e622d))
* **rc-player:** make dynamic color diagnostics reproducible ([#4037](https://github.com/yschimke/rc-players/issues/4037)) ([a2b9656](https://github.com/yschimke/rc-players/commit/a2b9656fa2162ae15cb659bf6b6a5923e43bae12))
* **rc-player:** match Java text layout modes ([#3663](https://github.com/yschimke/rc-players/issues/3663)) ([432e73d](https://github.com/yschimke/rc-players/commit/432e73d3400eebe02fa0563df5749a055bbdc383))
* **rc-player:** mirror integer values into float state ([#3632](https://github.com/yschimke/rc-players/issues/3632)) ([03bbd64](https://github.com/yschimke/rc-players/commit/03bbd640c9406e5c74eeb75248d3a63c13abe0c7))
* **rc-player:** named-value changes rebuild RcPlayerState and discard animation and touch state ([#4181](https://github.com/yschimke/rc-players/issues/4181)) ([db66e7a](https://github.com/yschimke/rc-players/commit/db66e7a8143958684a2f2cd4dda4c758bcb31760))
* **rc-player:** only adopt same-component ComponentValues nested in containers ([#2751](https://github.com/yschimke/rc-players/issues/2751)) ([2b05832](https://github.com/yschimke/rc-players/commit/2b05832056f35accab31a636141b4fbd0bd39f0c))
* **rc-player:** paint drawWithContent fills at full component bounds ([#2755](https://github.com/yschimke/rc-players/issues/2755)) ([80e5604](https://github.com/yschimke/rc-players/commit/80e5604e48951b21098d20c6a9f040385c73c92e))
* **rc-player:** paint TEXT_LAYOUT (208) instead of silently dropping it ([#2905](https://github.com/yschimke/rc-players/issues/2905)) ([9fab702](https://github.com/yschimke/rc-players/commit/9fab70247c9c201f7dcad89c567d68c51bfedc52))
* **rc-player:** parse the accessibility-semantics op (250) instead of truncating ([#2734](https://github.com/yschimke/rc-players/issues/2734)) ([c21e87f](https://github.com/yschimke/rc-players/commit/c21e87fc7684de8da84f33bf76fab7e528d68788))
* **rc-player:** preserve JVM text correctness ([#4039](https://github.com/yschimke/rc-players/issues/4039)) ([54606af](https://github.com/yschimke/rc-players/commit/54606aff9daf14889c0590b2392ce5d1048fa6b9))
* **rc-player:** preserve lexical theme and canvas scope ([#3655](https://github.com/yschimke/rc-players/issues/3655)) ([e090fe7](https://github.com/yschimke/rc-players/commit/e090fe7ec177c922623a436407f8342dc308a318))
* **rc-player:** refresh the vendored player to 53e19e93 and keep weighted children measurable ([#3465](https://github.com/yschimke/rc-players/issues/3465)) ([6bbdb14](https://github.com/yschimke/rc-players/commit/6bbdb14e8fddecf21954645cf2f88d58c33be711))
* **rc-player:** render text published by lookup operations on the CMP/Wasm lane ([#3461](https://github.com/yschimke/rc-players/issues/3461)) ([f403a62](https://github.com/yschimke/rc-players/commit/f403a62932ce16d14037330b4b94c48f43d6e09f))
* **rc-player:** render tinted icons ([#3937](https://github.com/yschimke/rc-players/issues/3937)) ([b33addf](https://github.com/yschimke/rc-players/commit/b33addfa285ac64034a34af210aa47b2f9bf2a67))
* **rc-player:** replay layout color attributes ([#3629](https://github.com/yschimke/rc-players/issues/3629)) ([58a8cde](https://github.com/yschimke/rc-players/commit/58a8cde687acb37225b7950567f3d04df05225ae))
* **rc-player:** replay root layout state operations ([#3631](https://github.com/yschimke/rc-players/issues/3631)) ([fed7145](https://github.com/yschimke/rc-players/commit/fed7145634acc55f928cba2703941aeda4fc5e02))
* **rc-player:** resolve branded typefaces in both embedded lanes ([#4174](https://github.com/yschimke/rc-players/issues/4174)) ([87d9cde](https://github.com/yschimke/rc-players/commit/87d9cdeef64031a613eea02d0e5789b7aa45885e))
* **rc-player:** resolve ColorTheme indices and modes in every player ([#3962](https://github.com/yschimke/rc-players/issues/3962)) ([bdb4e10](https://github.com/yschimke/rc-players/commit/bdb4e1076a3fb83b980db7e0dbd12aabfabd284c))
* **rc-player:** resolve colours computed in a draw-content block ([#4171](https://github.com/yschimke/rc-players/issues/4171)) ([62b72c4](https://github.com/yschimke/rc-players/commit/62b72c4fc9aca00232dc5cea8c7c42122d47ee1f))
* **rc-player:** resolve dynamic path coords + content-wrapper sizes ([#2753](https://github.com/yschimke/rc-players/issues/2753)) ([382e087](https://github.com/yschimke/rc-players/commit/382e087e8c89a7f108fb53c823aeb44def888463))
* **rc-player:** resolve embedded theme colors ([#3952](https://github.com/yschimke/rc-players/issues/3952)) ([e3e508e](https://github.com/yschimke/rc-players/commit/e3e508ecc851f85ad9ccaf695a28c9b036229640))
* **rc-player:** resolve size-relative corner radii on MODIFIER_ROUNDED_CLIP_RECT ([#2978](https://github.com/yschimke/rc-players/issues/2978)) ([b09e39c](https://github.com/yschimke/rc-players/commit/b09e39c3a5a25a13bd2aeea1ff828737bd1a898d))
* **rc-player:** resolve the default font family and honour requested weight ([#3468](https://github.com/yschimke/rc-players/issues/3468)) ([dc51062](https://github.com/yschimke/rc-players/commit/dc51062a78fc9755bdd2342daaa86487c3681b82))
* **rc-player:** scale dp-typed size modifiers by generation density ([#2757](https://github.com/yschimke/rc-players/issues/2757)) ([fe8cd1e](https://github.com/yschimke/rc-players/commit/fe8cd1e6dfa39f55d46350c97f7629477314c786))
* **rc-player:** stop applying padding twice at density != 1 ([#4727](https://github.com/yschimke/rc-players/issues/4727)) ([60c7710](https://github.com/yschimke/rc-players/commit/60c771094f4cfe9c11b5b86f3f5a9285c7392da6))
* **rc-player:** stop doubling the rounded clip radius at density != 1 ([#4710](https://github.com/yschimke/rc-players/issues/4710)) ([72cb7d0](https://github.com/yschimke/rc-players/commit/72cb7d070d69827dc7d973e9ba1bf13471e7332c))
* **rc-player:** stop the CMP player doubling padding at density != 1 ([#4766](https://github.com/yschimke/rc-players/issues/4766)) ([f6a9ad3](https://github.com/yschimke/rc-players/commit/f6a9ad3810e6e1bbed695273978cbde5c22fdbb2))
* **rc-player:** stop the CMP player doubling the rounded clip radius ([#4744](https://github.com/yschimke/rc-players/issues/4744)) ([e6439e4](https://github.com/yschimke/rc-players/commit/e6439e4a752fc3dcb3e3439758b9855ba68c7944))
* **rc-player:** track diagnostic task output ([#4045](https://github.com/yschimke/rc-players/issues/4045)) ([f3e00ff](https://github.com/yschimke/rc-players/commit/f3e00ffd8b98b36cda67b1443a3ca2887ebdd35d))
* **rc-player:** un-strand RcNamedValueRenderTest from the old source set ([#4186](https://github.com/yschimke/rc-players/issues/4186)) ([c95f18f](https://github.com/yschimke/rc-players/commit/c95f18f0a1d7d4920c8f4e491e4e631540c41009))
* **rc-player:** unrepresentable named types, colliding font identities, swallowed cancellation ([#4198](https://github.com/yschimke/rc-players/issues/4198)) ([4a0cfe2](https://github.com/yschimke/rc-players/commit/4a0cfe271e04b7c28aafc127d189ee5575bb308c))
* **release:** check the Swift tag before writing, and compute one snapshot version ([#4208](https://github.com/yschimke/rc-players/issues/4208)) ([dcff72e](https://github.com/yschimke/rc-players/commit/dcff72e6f0d46089a4d6111118ed195b749fd6c0))
* **release:** publish Apple targets from macOS, and make the Swift tag resolvable ([#4197](https://github.com/yschimke/rc-players/issues/4197)) ([3f0040e](https://github.com/yschimke/rc-players/commit/3f0040e998d9a1b41c16af31ab60b2db4c325382))
* **remote-compose-player:** honor DP density behavior for padding ([#2768](https://github.com/yschimke/rc-players/issues/2768)) ([21ad959](https://github.com/yschimke/rc-players/commit/21ad959f3f578623ec5cd5622d98586ccdca460c))
* **remote-compose-player:** scale corners, spacing, offset, border under DP density ([#2769](https://github.com/yschimke/rc-players/issues/2769)) ([a8a722c](https://github.com/yschimke/rc-players/commit/a8a722c2a17bdc6dc31d998c756c801519c9cd63))
* **serve:** register the vendored typefaces for the browser Remote Compose lane ([#3507](https://github.com/yschimke/rc-players/issues/3507)) ([02a8b6c](https://github.com/yschimke/rc-players/commit/02a8b6c87005a170669aa0d68f3dd336c315ac33))
* **serve:** survive a shadowed embedded player, and stop starving theme optimization ([#4464](https://github.com/yschimke/rc-players/issues/4464)) ([2dd39c7](https://github.com/yschimke/rc-players/commit/2dd39c7997c3504d24df933cb1beccb6d0500d6f))


### Performance Improvements

* **rc-compare:** hand the CMP/Wasm player each document in place, and capture on convergence ([#3508](https://github.com/yschimke/rc-players/issues/3508)) ([cfb2536](https://github.com/yschimke/rc-players/commit/cfb2536d5f8a66298c3964cb832351a867296f1b))
* **rc-compare:** let the parity lane skip the player's snapshot-handoff tail ([#3466](https://github.com/yschimke/rc-players/issues/3466)) ([7db26b0](https://github.com/yschimke/rc-players/commit/7db26b0fa7988c6bff8c7f1435682b98cd6f8bc2))
* **serve:** pool the cmp-jvm render workers instead of a JVM per document ([#3514](https://github.com/yschimke/rc-players/issues/3514)) ([8c3c828](https://github.com/yschimke/rc-players/commit/8c3c8287c75516633dfdced014e7dd7d5c517b2a))

## Changelog

Releases of the Remote Compose players. The line continues compose-ai-tools', which published these
coordinates through 1.54.0 — see that repository's changelog for anything before the extraction.
