// Küratörlü ayetler için kısa açıklamalar. Ana akım tefsirlerin ortak anlayışına dayalı özet; tefsir yerine geçmez.
const Map<String, String> kAyahNotes = {
  '2:153':
      "Ayet, imtihanlarla karşılaşan müminlere iki dayanak gösterir: sabır ve namaz. Sabır, zorluk karşısında dirençli ve ölçülü kalmayı; namaz ise Allah'a yönelip O'ndan güç almayı anlatır. Allah'ın sabredenlerle beraber olduğunun bildirilmesi, kişinin yalnız olmadığını hatırlatan teselli edici bir müjdedir.",
  '2:155':
      "Ayet, dünya hayatında müminin korku, açlık, mal, can ve ürün kayıplarıyla denenebileceğini açıkça haber verir. Böylece zorluklar şaşırtıcı bir durum olmaktan çıkar, imtihanın bir parçası olarak görülür. Sonunda sabredenlere müjde verilir; yani sıkıntıya dayanan kişi Allah katında karşılıksız kalmaz.",
  '2:286':
      "Ayet, Allah'ın kula gücünün yeteceği kadar sorumluluk yüklediğini bildirir. Herkes kendi kazandığının karşılığını görür. Ayetin devamı, unutma ve yanılma hâlinde sorumlu tutulmamak, ağır yüklerden korunmak, affedilmek ve rahmet görmek için yapılan bir duadır. Mesaj, Allah'ın kuluna merhametli ve kolaylaştırıcı olduğudur.",
  '3:200':
      "Ayet müminlere dört şey öğütler: sabretmek, sabırda düşmanlarından üstün olmak, sınırda ve cihada hazır bulunmak, Allah'a karşı gelmekten sakınmak. Bütün bunların hedefi felah, yani kurtuluş ve başarıdır. Ayet, sabrın yalnız bireysel bir erdem değil, toplumca da gösterilmesi gereken kararlı bir duruş olduğunu vurgular.",
  '39:10':
      "Ayet, inanan kullara Allah'a karşı sorumluluk bilinciyle yaşamalarını, bu dünyada iyilik yapanlar için güzel bir karşılık bulunduğunu hatırlatır. Yeryüzünün geniş olduğu bildirilir; yani kişi dar bir ortamda kalmaya mahkûm değildir. Sabredenlerin ecrinin hesapsız verileceği müjdesi ayetin merkezindeki mesajdır.",
  '13:28':
      "Ayet, iman edenlerin kalplerinin Allah'ı anmakla huzura kavuştuğunu söyler. Sonra dikkat çekerek aynı gerçeği tekrar eder: kalpler ancak Allah'ı anmakla huzur bulur. Burada vurgulanan, dünyanın telaşı içinde yorulan insan kalbinin gerçek sükûnetinin Allah'a yönelmek ve O'nu hatırlamakla olduğudur.",
  '89:27':
      "Ayet, nefs-i mutmainne diye anılan, huzura ermiş can için bir hitaptır. Allah'a güvenen ve O'nun takdirinden hoşnut olan kişinin ahirette yüce bir çağrıyla karşılanacağını hatırlatır. Mesaj, iç huzurun imanla bağlantılı olduğudur.",
  '48:4':
      "Ayet, müminlerin kalplerine güven ve huzur indirenin Allah olduğunu bildirir. Bu güven, imanlarının kat kat artmasına vesile olur. Göklerdeki ve yerdeki orduların Allah'a ait olduğu, O'nun her şeyi bilen ve hikmetle hükmeden olduğu belirtilir. Mesaj, gerçek sükûnetin Allah'tan geldiğidir.",
  '10:62':
      "Ayet, Allah'ın dostlarına korku olmadığını ve onların üzülmeyeceğini bildirir. Devamındaki ayette bu kişiler, iman edip Allah'a karşı sorumluluk bilinciyle yaşayanlar olarak anlatılır. Mesaj, Allah'a yakın olan kişinin ne korku taşıyacağı ne de üzüntü duyacağı yönündeki müjdedir.",
  '39:53':
      "Ayet, kendilerine haksızlık edip aşırıya kaçan kullara Allah'ın rahmetinden umut kesmemelerini söyler. Allah'ın günahların hepsini bağışlayabileceği, çünkü O'nun çok bağışlayan ve çok merhametli olduğu bildirilir. Ayet, hata yapan insana ümitsizliğe düşmeden Allah'a dönme kapısının açık olduğunu hatırlatır.",
  '94:6':
      "Ayet, güçlükle birlikte bir kolaylık bulunduğunu bildirir. Burada kolaylık, güçlüğün hemen ardında ve onunla beraber anılır. Mesaj, sıkıntının sürekli olmadığı, Allah'ın kuluna rahatlık da verdiği ve insanın zor günlerde umudunu koruması gerektiğidir. Ayet, sıkıntı çeken kalbe teselli sunar.",
  '12:87':
      "Ayet, Hz. Yâkub'un oğullarına Yûsuf'u ve kardeşini aramalarını söylediği anı anlatır. Allah'ın rahmetinden ümit kesmemeleri öğütlenir ve ümitsizliğin imanla bağdaşmadığı belirtilir. Mesaj, ne kadar zor durumda olunursa olunsun Allah'ın rahmetine güvenmenin ve çabayı sürdürmenin gerekliliğidir.",
  '93:3':
      "Ayet, Allah'ın Peygamberine seslenerek Rabbinin onu ne bıraktığını ne de ona darıldığını bildirir. Mesaj, Allah'ın kulunu yalnız bırakmadığı ve ona yönelik ilgisinin devam ettiğidir. Ayet, kendini yalnız hisseden her mümin için güven ve teselli veren bir hatırlatma olarak anlaşılır.",
  '14:7':
      "Ayet, Allah'ın şükredenlere nimetini artıracağını bildirir. Nankörlük edenler için ise azabın şiddetli olacağı hatırlatılır. Şükür, verilen nimetin Allah'tan geldiğini bilmek ve bunu kalp, dil ve davranışla göstermektir. Ayet, şükrün nimetin artmasına vesile olduğunu anlatır.",
  '2:152':
      "Ayet, Allah'ı anan kula Allah'ın da onu anacağını bildirir. Ardından şükretmek ve nankörlük etmemek emredilir. Mesaj, kul ile Rabbi arasındaki karşılıklı yakınlıktır: kulun zikri ve şükrü, Allah'ın kulunu anmasıyla karşılık bulur. Ayet, anmanın ve şükrün birlikte anılmasıyla dikkat çeker.",
  '16:18':
      "Ayet, Allah'ın nimetlerinin sayılarak bitirilemeyeceğini bildirir. İnsan sayısız nimet içinde yaşar ve çoğunu fark etmez. Ayetin sonunda Allah'ın bağışlayan ve merhamet eden olduğu söylenir. Mesaj, kulun şükürde kusurlu kalsa da Allah'ın rahmetine sığınabileceğidir. Ayet, nimetleri fark etmeye ve minnet duymaya davet eder.",
  '16:78':
      "Ayet, insanın annesinin karnından hiçbir şey bilmez hâlde çıktığını, Allah'ın ona kulak, göz ve kalp verdiğini hatırlatır. Bunlar bilgi edinme ve kavrama araçlarıdır. Verilen bu imkânların amacı olarak şükretme gösterilir. Mesaj, insanın sahip olduğu yeteneklerin Allah'ın bir lütfu olduğudur.",
  '65:3':
      "Ayetin bu bölümü, Allah'a karşı sorumluluk bilinciyle yaşayanlara ummadıkları yerden rızık nasip edileceğini bildirir. Allah'a güvenen için O'nun yeterli olduğu vurgulanır. Allah'ın her şey için bir ölçü koyduğu belirtilir. Mesaj tevekkül ve Allah'ın takdirine güvendir.",
  '3:159':
      "Ayet, Peygamberin Allah'ın rahmeti sayesinde müminlere yumuşak davrandığını anlatır. Kaba ve katı kalpli olsaydı insanların çevresinden dağılacağı söylenir. Affetmek, mağfiret dilemek ve işlerde danışmak öğütlenir. Karar verildikten sonra Allah'a güvenilmesi istenir. Allah, kendisine güvenenleri sever.",
  '3:160':
      "Ayet, Allah'ın yardım ettiği kişiyi hiç kimsenin yenemeyeceğini, Allah yardımsız bırakırsa ona başka kimsenin yardım edemeyeceğini bildirir. Bu nedenle müminlerin yalnız Allah'a güvenmeleri istenir. Mesaj, gerçek desteğin Allah'tan geldiği ve tevekkülün imanın bir gereği olduğudur.",
  '9:51':
      "Ayet, Peygambere şunu söylemesini bildirir: “Allah'ın bizim için yazdığından başkası bize ulaşmaz. O bizim sahibimiz ve yardımcımızdır.” Bu nedenle müminler yalnız Allah'a dayanıp güvenmelidir. Mesaj, takdire teslimiyet ve Allah'ın her durumda kulunun yanında olduğuna güvendir.",
  '25:58':
      "Ayet, ölümsüz ve diri olan Allah'a güvenmeyi, O'nu överek tesbih etmeyi öğütler. Allah, kullarının günahlarından haberdar olmaya yeter. Mesaj, fani olanlara değil ebedi olana dayanmak gerektiği, kulun yaptıklarından Allah'ın haberdar olduğu ve bunun yeterli olduğudur.",
  '2:186':
      "Ayet, Allah'ın kullarına yakın olduğunu ve kendisine dua edenin duasına karşılık verdiğini bildirir. Kulların da Allah'ın davetine uyup O'na inanmaları istenir. Böylece doğru yola erebilecekleri belirtilir. Mesaj, duanın aracısız olarak doğrudan Allah'a yapılabileceği ve Allah'ın kuluna yakınlığıdır.",
  '40:60':
      "Ayet, Allah'ın kullarına kendisine dua etmelerini emrettiğini ve duaya karşılık vereceğini bildirir. Buna karşılık, Allah'a kulluk etmeyi kibirlerine yediremeyenler için ağır bir uyarı yapılır. Mesaj, duanın kulluğun bir ifadesi olduğudur.",
  '7:55':
      "Ayet, Rabbe gönülden ve gizlice yalvarmayı öğütler. Allah'ın aşırı gidenleri sevmediği belirtilir. Dua, içtenlik, alçakgönüllülük ve edep içinde yapılmalıdır. Mesaj, duanın gösterişten uzak, samimi bir yönelişle Allah'a sunulması gerektiğidir. Ayet, duanın kalpten gelen bir yakarış olduğunu hatırlatır ve edebe dikkat çeker.",
  '27:62':
      "Ayet, darda kalanın yakarışına karşılık veren, sıkıntıyı gideren ve insanları yeryüzünün sahipleri yapan Allah'ı hatırlatır. Soru biçimindeki anlatım, Allah'tan başka böyle bir güç bulunmadığını anlatır. İnsanların az düşündükleri belirtilir. Mesaj, sıkıntıda yalnız Allah'a sığınmaktır. Ayet, insanı kendi gücüne değil Allah'ın yakınlığına bakmaya çağırır.",
  '3:173':
      "Ayet, “Düşmanınız size karşı ordu topladı, onlardan korkun” diye uyarılan müminlerin imanlarının arttığını ve “Allah bize yeter, O ne güzel vekildir” dediklerini anlatır. Mesaj, korkutulduklarında müminin korkuya değil Allah'a güvene yönelmesidir; bu söz tevekkülün kalbi güçlendirdiğini gösterir.",
  '41:30':
      "Ayet, “Rabbimiz Allah'tır” deyip sonra doğru yolda dosdoğru devam edenlere, ölüm anında meleklerin inip korkmamalarını, üzülmemelerini ve cennetle sevinmelerini söyleyeceğini bildirir. Melekler, dünyada ve ahirette onların dostudur. Mesaj, imanda istikrarın Allah katında büyük bir müjde taşıdığıdır.",
  '46:13':
      "Ayet, “Rabbimiz Allah'tır” deyip sonra da dosdoğru gidenlere korku olmadığını, onların üzülmeyeceğini bildirir. İman etmek ve o yolda istikrar göstermek, kişiyi korku ve hüzünden uzak kılar. Mesaj, imanın sağlam ve sürekli olmasının güven ve huzur getirdiğidir.",
  '20:46':
      "Ayet, Allah'ın Mûsâ ve Hârûn'a Firavun'a giderken korkmamalarını söylediğini anlatır. Allah onlarla beraberdir, görür ve işitir. Mesaj, Allah'ın kullarını kendi görevlerinde yalnız bırakmadığı ve O'nun yanında olmanın korkuyu gidereceğidir. Ayet, görevle karşılaşan müminin kalbine güven verir.",
  '9:40':
      "Ayet, Peygamberin Mekke'den çıkarıldığı sırada mağarada arkadaşına, “Üzülme, Allah bizimledir” dediğini ve Allah'ın ona güven verip yardım ettiğini anlatır. Mesaj, ortam ne kadar zor görünürse görünsün Allah'ın yardımının mümine yakın olduğu ve Allah'ın sözünün her şeyden üstün olduğudur.",
  '3:134':
      "Ayet, Allah'a karşı sorumluluk bilinciyle yaşayanların özelliklerini sayar: bollukta da darlıkta da Allah yolunda harcarlar, öfkelerini yutarlar ve insanların kusurlarını bağışlarlar. Allah, iyilik yapanları sever. Mesaj, öfkeye hâkim olmanın ve affetmenin güzel ahlakın parçası olduğudur.",
  '24:22':
      "Ayet, bolluk ve imkân sahibi olanlara, yakınlarına, yoksullara ve Allah yolunda hicret edenlere yardım etmeme yemini etmemelerini öğütler. Onlardan affetmeleri ve geçmeleri istenir. Allah'ın kendilerini bağışlamasını isteyenlerin de bağışlamayı öğrenmesi gerektiği hatırlatılır. Mesaj, bağışlayıcı olmanın ve yardımı kesmemenin güzel bir ahlak olduğudur.",
  '42:40':
      "Ayet, bir kötülüğün karşılığının dengi bir karşılık olduğunu, ancak affedip barışmanın daha üstün olduğunu bildirir. Affedenin ecri Allah'a aittir. Allah zulmedenleri sevmez. Mesaj, hakkını aramakla birlikte bağışlamanın ve barışmanın Allah katında değerli olduğudur. Ayet, adil karşılık ile bağışlama arasındaki dengeyi gösterir.",
  '7:199':
      "Ayet, Peygambere affı tercih etmesini, iyiliği ve uygun olanı emretmesini, bilgisizlerden yüz çevirmesini söyler. Mesaj, hoşgörünün ve güzel ahlakın temel bir ilke olduğu, insanlarla ilişkilerde sabırlı ve bağışlayıcı davranmanın gerektiğidir. Ayet, kişiyi kırıcı tepkilerden uzak durmaya çağırır.",
  '41:34':
      "Ayet, iyilikle kötülüğün bir olmayacağını bildirir ve kötülüğü en güzel şekilde savmayı öğütler. Böyle yapıldığında aranızda düşmanlık bulunan kişi yakın bir dost gibi olabilir. Mesaj, güzel davranışın kalpleri yumuşattığı ve ilişkileri onardığıdır. Ayet, kötülüğe kötülükle değil güzellikle karşılık vermenin insanı olgunlaştırdığına işaret eder.",
  '4:58':
      "Ayet, emanetlerin ehline teslim edilmesini ve insanlar arasında hükmederken adaletle davranılmasını emreder. Allah bu öğüdün ne güzel olduğunu belirtir ve her şeyi işittiğini, gördüğünü hatırlatır. Mesaj, emanete sadakatin ve adaletin Allah'ın istediği temel değerler olduğudur.",
  '4:135':
      "Ayet, müminlerden kendileri, anne babaları ve yakınları aleyhine olsa bile Allah için adaleti gözetmelerini ister. Zengin ya da yoksul olması fark etmez. Hevaya uyup adaletten sapmak sakındırılır ve Allah'ın yapılanlardan haberdar olduğu hatırlatılır. Mesaj, adaletin kişisel çıkarın üstünde olduğudur.",
  '5:8':
      "Ayet, müminlerden Allah için adaleti ayakta tutan şahitler olmalarını ister. Bir topluluğa duyulan öfkenin adaletsizliğe sürüklememesi gerektiği vurgulanır. Adil olmak Allah'a karşı sorumluluk bilincine daha yakın bir davranış olarak anılır. Mesaj, hasmına karşı bile adaletli olmaktır.",
  '16:90':
      "Ayet, Allah'ın adaleti, iyilik yapmayı ve yakınlara yardım etmeyi emrettiğini; hayasızlığı, kötülüğü ve haddi aşmayı yasakladığını bildirir. Allah, düşünüp öğüt alınsın diye bunları hatırlatır. Ayet, ahlaki ve toplumsal hayatın temel ilkelerini kısa ve kapsamlı bir şekilde özetler.",
  '17:23':
      "Ayet, yalnız Allah'a kulluk etmenin ve anne babaya iyilik etmenin Rabbin buyruğu olduğunu bildirir. Anne baba yaşlandığında onlara öf bile denmemesi, azarlanmamaları ve güzel söz söylenmesi istenir. Mesaj, anne babaya saygı ve nezaketin tevhid bilinciyle birlikte anıldığıdır.",
  '17:24':
      "Ayet, anne babaya karşı merhametle alçakgönüllü olmayı öğütler ve onlar için bir dua öğretir: “Rabbim, küçükken beni yetiştirdikleri gibi sen de onlara merhamet et.” Mesaj, anne babanın emeğini hatırlamanın ve onlara hem davranışla hem dua ile iyilik etmenin değeridir.",
  '31:14':
      "Ayet, Allah'ın insana anne babasına iyi davranmasını tavsiye ettiğini bildirir. Anne çocuğunu güçsüzlük üstüne güçsüzlükle taşımıştır; çocuğun sütten kesilmesi iki yıl içinde olur. İnsandan hem Allah'a hem anne babaya şükretmesi istenir. Dönüş Allah'adır. Mesaj, anne babanın hakkının büyüklüğüdür.",
  '29:8':
      "Ayet, insana anne babasına iyi davranmasının tavsiye edildiğini bildirir. Ancak onlar Allah'a ortak koşmaya zorlarsa onlara bu konuda itaat edilmez. Dönüş Allah'adır ve O yapılanları bildirecektir. Mesaj, anne babaya iyilikle birlikte inanç konusunda Allah'a bağlılığın öncelikli olduğudur.",
  '21:107':
      "Ayet, Allah'ın Peygamberi âlemlere rahmet olarak gönderdiğini bildirir. Mesaj, Peygamberin getirdiği vahyin ve örnek ahlakın âlemler için merhamet kaynağı olduğudur. Bu ifade, İslam'ın şefkat ve rahmet yönünü vurgulayan kısa ama kapsamlı bir hatırlatmadır.",
  '9:128':
      "Ayet, müminlere kendi içlerinden bir peygamber geldiğini anlatır. Onların sıkıntıya düşmesi ona ağır gelir, onların iyiliğine düşkündür ve müminlere karşı çok şefkatli ve merhametlidir. Mesaj, Peygamberin ümmetine duyduğu derin ilgi ve sevgidir. Ayet, Peygamberin müminlerle olan yakın ve sevgi dolu bağını anlatır.",
  '90:17':
      "Ayet, iman edip birbirine sabrı ve merhameti tavsiye edenlerden olmanın değerini bildirir. Burada imanla birlikte toplumsal sorumluluk anılır: sabretmeyi ve merhametli olmayı birbirine öğütlemek. Mesaj, imanın yalnız bireysel olmadığı, birlikte iyiliği teşvik etmeyi de içerdiğidir.",
  '76:8':
      "Ayet, iyi kulların kendi canları çektiği hâlde yiyeceklerini yoksula, yetime ve esire yedirdiklerini anlatır. Mesaj, ihtiyaç duyduğu hâlde başkasını düşünmenin ve muhtaçlara yardım etmenin Allah katında değerli bir davranış olduğudur. Ayet, cömertliği ve merhameti övücü bir örnektir.",
  '35:28':
      "Ayet, Allah'tan hakkıyla korkanların ancak bilginler olduğunu bildirir. Önceki cümlelerde insanların, hayvanların ve doğanın türlü renklerle yaratıldığına dikkat çekilir. Mesaj, Allah'ın yaratışını inceleyen ve bilen kişinin O'na karşı saygı ve sorumluluk duyduğudur. Ayet, ilim ile Allah'a saygı arasındaki ilişkiyi hatırlatır.",
  '39:9':
      "Ayet, geceleyin secde edip ayakta durarak ibadet eden, ahiretten çekinen ve Rabbinin rahmetini uman kişiyle diğerlerinin bir olamayacağını anlatır. Bilenlerle bilmeyenlerin eşit olmadığı belirtilir. Mesaj, ilmin ve akıl sahibi olmanın öğüt almakla anlam kazandığıdır. Ayet, ibadet eden ve bilen kişinin değerine dikkat çeker.",
  '58:11':
      "Ayet, müminlerin toplantılarda yer açmalarını ve kalkmaları istendiğinde kalkmalarını öğütler. Bu davranışa karşılık Allah'ın onlara genişlik vereceği ve inananlarla ilim verilenleri derecelerle yükselteceği bildirilir. Mesaj, güzel edebin ve ilmin Allah katında değerli olduğudur. Ayet, toplu yaşamda birbirine yer açmanın bir incelik olduğunu hatırlatır.",
  '96:5':
      "Bu bölüm, Kur'an'ın ilk inen ayetlerindendir ve “Oku” emriyle başlayan sürenin parçasıdır. Allah'ın insana kalemle öğrettiği ve bilmediğini bildirdiği belirtilir. Rabbin en büyük kerem sahibi olduğu vurgulanır. Mesaj, ilmin Allah'ın bir lütfu olduğu ve öğrenmenin değeridir.",
};
