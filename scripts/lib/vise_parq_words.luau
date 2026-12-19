--!strict
-- vise_parq_words: what gives Parq its voice, a slightly too smooth estate agent for concrete.
--   tagline  one line on the start screen, a different one each time the app opens
--   pitch    the agent's line about a bay, the same for a bay every time (picked by its key)
-- Every language has the same number of lines in each list, in the same order.

local W: { [string]: { tagline: { string }, pitch: { string } } } = {
    en = {
        tagline = {
            "Concrete. But yours.", "Your car deserves a home.", "Real estate, one spot at a time.",
            "Park like you own the place.", "No more circling the block.", "Pay once. Park forever.",
            "Small spots. Big empire.", "Location, location, location.",
        },
        pitch = {
            "Freshly painted lines. Mostly.", "Close to the stairs. Allegedly.", "Only smells of oil on Tuesdays.",
            "Previous owner: a very careful dentist.", "Wide enough to open both doors.", "No pillar in the way. We checked twice.",
            "The neighbours never complain.", "A view of fine concrete.", "Perfect for a quick getaway.",
            "Shade all day, guaranteed.", "Some call it a spot. We call it a lifestyle.", "Zero door dings since last week.",
        },
    },
    de = {
        tagline = {
            "Beton. Aber deiner.", "Dein Auto verdient ein Zuhause.", "Immobilien, ein Platz nach dem anderen.",
            "Park, als gehört dir der Laden.", "Nie wieder Runden drehen.", "Einmal zahlen. Für immer parken.",
            "Kleine Plätze. Großes Imperium.", "Lage, Lage, Lage.",
        },
        pitch = {
            "Frisch gestrichene Linien. Größtenteils.", "Nah an der Treppe. Angeblich.", "Riecht nur dienstags nach Öl.",
            "Vorbesitzer: ein sehr vorsichtiger Zahnarzt.", "Breit genug für beide Türen.", "Keine Säule im Weg. Zweimal geprüft.",
            "Die Nachbarn beschweren sich nie.", "Blick auf erstklassigen Beton.", "Perfekt für schnelle Abgänge.",
            "Den ganzen Tag Schatten. Garantiert.", "Andere sagen Parkplatz. Wir sagen Lebensgefühl.", "Seit letzter Woche keine Türdellen.",
        },
    },
    fr = {
        tagline = {
            "Du béton. Mais à vous.", "Votre voiture mérite un chez-soi.", "L'immobilier, une place à la fois.",
            "Garez-vous comme chez vous.", "Fini de tourner en rond.", "Payez une fois. Garez-vous pour toujours.",
            "Petites places. Grand empire.", "L'emplacement avant tout.",
        },
        pitch = {
            "Lignes fraîchement peintes. En gros.", "Près de l'escalier. Paraît-il.", "Ne sent l'huile que le mardi.",
            "Ancien propriétaire : un dentiste très prudent.", "Assez large pour ouvrir les deux portes.", "Aucun pilier gênant. Vérifié deux fois.",
            "Les voisins ne se plaignent jamais.", "Vue imprenable sur du béton de qualité.", "Parfait pour filer en vitesse.",
            "De l'ombre toute la journée, garanti.", "Certains disent place. Nous disons art de vivre.", "Aucune bosse de portière depuis la semaine dernière.",
        },
    },
    es = {
        tagline = {
            "Hormigón. Pero tuyo.", "Tu coche merece un hogar.", "Inmuebles, plaza a plaza.",
            "Aparca como si fuera tuyo.", "Se acabó dar vueltas.", "Paga una vez. Aparca para siempre.",
            "Plazas pequeñas. Imperio grande.", "Ubicación, ubicación, ubicación.",
        },
        pitch = {
            "Líneas recién pintadas. Casi todas.", "Cerca de la escalera. Dicen.", "Solo huele a aceite los martes.",
            "Dueño anterior: un dentista muy cuidadoso.", "Caben abiertas las dos puertas.", "Sin columnas. Lo miramos dos veces.",
            "Los vecinos nunca se quejan.", "Vistas a hormigón de primera.", "Perfecta para una huida rápida.",
            "Sombra todo el día, garantizado.", "Otros dicen plaza. Nosotros, estilo de vida.", "Ni un golpe en la puerta desde la semana pasada.",
        },
    },
    it = {
        tagline = {
            "Cemento. Ma tuo.", "La tua auto merita una casa.", "Immobili, un posto alla volta.",
            "Parcheggia da padrone.", "Basta girare a vuoto.", "Paghi una volta. Parcheggi per sempre.",
            "Posti piccoli. Impero grande.", "Posizione, posizione, posizione.",
        },
        pitch = {
            "Strisce appena ridipinte. Più o meno.", "Vicino alle scale. Pare.", "Sa di olio solo il martedì.",
            "Ex proprietario: un dentista molto prudente.", "Si aprono entrambe le portiere.", "Niente colonne. Controllato due volte.",
            "I vicini non si lamentano mai.", "Vista su cemento di prima scelta.", "Perfetto per una fuga veloce.",
            "Ombra tutto il giorno, garantito.", "Altri dicono posto auto. Noi diciamo stile di vita.", "Nessuna ammaccatura dalla settimana scorsa.",
        },
    },
    pt = {
        tagline = {
            "Concreto. Mas seu.", "Seu carro merece um lar.", "Imóveis, uma vaga por vez.",
            "Estacione como se fosse o dono.", "Chega de dar voltas.", "Pague uma vez. Estacione para sempre.",
            "Vagas pequenas. Império grande.", "Localização, localização, localização.",
        },
        pitch = {
            "Faixas recém-pintadas. Quase todas.", "Perto da escada. Dizem.", "Só cheira a óleo às terças.",
            "Dono anterior: um dentista muito cuidadoso.", "Dá para abrir as duas portas.", "Sem pilares. Conferimos duas vezes.",
            "Os vizinhos nunca reclamam.", "Vista para concreto de primeira.", "Perfeita para uma fuga rápida.",
            "Sombra o dia todo, garantido.", "Uns dizem vaga. Nós dizemos estilo de vida.", "Nenhum amassado desde a semana passada.",
        },
    },
    pl = {
        tagline = {
            "Beton. Ale twój.", "Twoje auto zasługuje na dom.", "Nieruchomości, miejsce po miejscu.",
            "Parkuj jak właściciel.", "Koniec z krążeniem.", "Płacisz raz. Parkujesz zawsze.",
            "Małe miejsca. Wielkie imperium.", "Lokalizacja, lokalizacja, lokalizacja.",
        },
        pitch = {
            "Świeżo malowane linie. Prawie.", "Blisko schodów. Podobno.", "Pachnie olejem tylko we wtorki.",
            "Poprzedni właściciel: bardzo ostrożny dentysta.", "Otworzysz oboje drzwi.", "Bez filarów. Sprawdzone dwa razy.",
            "Sąsiedzi nigdy nie narzekają.", "Widok na beton najwyższej klasy.", "Idealne do szybkiej ucieczki.",
            "Cień przez cały dzień, gwarantowane.", "Inni mówią miejsce. My mówimy styl życia.", "Zero wgnieceń od zeszłego tygodnia.",
        },
    },
    ru = {
        tagline = {
            "Бетон. Но твой.", "Твоя машина заслуживает дом.", "Недвижимость, место за местом.",
            "Паркуйся как хозяин.", "Хватит кружить по кварталу.", "Платишь раз. Паркуешься всегда.",
            "Маленькие места. Большая империя.", "Расположение решает всё.",
        },
        pitch = {
            "Свежая разметка. Почти.", "Рядом с лестницей. Говорят.", "Пахнет маслом только по вторникам.",
            "Прошлый владелец: очень аккуратный стоматолог.", "Откроются обе двери.", "Без колонн. Проверили дважды.",
            "Соседи никогда не жалуются.", "Вид на отборный бетон.", "Идеально для быстрого побега.",
            "Тень весь день, гарантируем.", "Кто-то скажет место. Мы скажем стиль жизни.", "Ни одной вмятины с прошлой недели.",
        },
    },
    ja = {
        tagline = {
            "コンクリート。でも、あなたのもの。", "愛車にも帰る場所を。", "不動産を、一枠ずつ。",
            "オーナー気分で駐車しよう。", "もうぐるぐる回らない。", "一度払えば、ずっと停められる。",
            "小さな枠、大きな帝国。", "立地、立地、立地。",
        },
        pitch = {
            "白線は塗りたて。だいたい。", "階段の近く。らしい。", "油の匂いは火曜日だけ。",
            "前の持ち主はとても慎重な歯医者。", "両側のドアが開く広さ。", "柱なし。二回確認済み。",
            "お隣さんは文句を言わない。", "上質なコンクリートの眺め。", "素早い脱出にぴったり。",
            "一日中日陰、保証付き。", "ただの駐車枠?いいえ、ライフスタイル。", "先週からドアパンチゼロ。",
        },
    },
    ko = {
        tagline = {
            "콘크리트. 하지만 당신 것.", "당신의 차에도 집이 필요해요.", "부동산, 한 칸씩.",
            "주인처럼 주차하세요.", "이제 빙빙 돌지 마세요.", "한 번 결제, 평생 주차.",
            "작은 칸, 큰 제국.", "입지, 입지, 입지.",
        },
        pitch = {
            "갓 칠한 선. 대부분은.", "계단 근처. 라고 합니다.", "기름 냄새는 화요일에만.",
            "전 주인: 아주 조심스러운 치과의사.", "양쪽 문이 다 열려요.", "기둥 없음. 두 번 확인.",
            "이웃은 절대 불평하지 않아요.", "최고급 콘크리트 전망.", "빠른 탈출에 딱.",
            "하루 종일 그늘, 보장.", "누군가는 주차칸, 우리는 라이프스타일.", "지난주부터 문콕 제로.",
        },
    },
    zh = {
        tagline = {
            "水泥地。但归你。", "你的车也值得一个家。", "房地产,一个车位一个车位来。",
            "停得像个老板。", "不用再绕圈找车位。", "付一次,停一辈子。",
            "车位虽小,帝国很大。", "地段,地段,还是地段。",
        },
        pitch = {
            "线是新画的。大部分。", "离楼梯很近。据说。", "只有周二有机油味。",
            "上一任车主:一位非常谨慎的牙医。", "两边车门都能打开。", "没有柱子。查了两遍。",
            "邻居从不抱怨。", "坐拥一流水泥景观。", "最适合快速开溜。",
            "全天阴凉,保证。", "别人叫车位,我们叫生活方式。", "上周以来零门碰。",
        },
    },
    zt = {
        tagline = {
            "水泥地。但歸你。", "你的車也值得一個家。", "房地產,一個車位一個車位來。",
            "停得像個老闆。", "不用再繞圈找車位。", "付一次,停一輩子。",
            "車位雖小,帝國很大。", "地段,地段,還是地段。",
        },
        pitch = {
            "線是新畫的。大部分。", "離樓梯很近。據說。", "只有週二有機油味。",
            "上一任車主:一位非常謹慎的牙醫。", "兩邊車門都能打開。", "沒有柱子。查了兩遍。",
            "鄰居從不抱怨。", "坐擁一流水泥景觀。", "最適合快速開溜。",
            "全天陰涼,保證。", "別人叫車位,我們叫生活方式。", "上週以來零門碰。",
        },
    },
}

return W
