KY DAI - CO TUONG

GOI NAY CO GI?
- KyDai-CoTuong.html: trang choi co tuong da lam moi giao dien, giu che do choi voi may va hai nguoi tren cung thiet bi.
- Lich su hien ky hieu nuoc di tieng Viet, co nut xem lai va xuat van dang van ban.
- Engine dung Zobrist hash, bang chuyen the, bang gia tri theo vi tri va sap xep nuoc di voi killer/history heuristic.
- AI co cac nhanh khai cuoc co ban, chi di nuoc trong sach khi nuoc van hop le va tu chuyen sang tim kiem neu lech khai cuoc.
- Co the chon mat ban Go am, Ngoc luc bao hoac Giay co; doi quan giua chu Han truyen thong va ky hieu tieng Viet. Am thanh nuoc di, bat quan, chieu, dem gio va ket thuc co tin hieu rieng; tuy chon bat/tat duoc ghi nho tren thiet bi.
- Trang canh bao truoc khi dong khi van dau chua ket thuc; may chi nhan hoa khi dang khong dan truoc hoac da qua 40 nuoc moi ben.
- Co giao dien sang/toi/theo thiet bi, dieu khien ban co bang phim, va PWA co the cai dat/chay offline voi may.
- Anh minh hoa o san dung ban 9 cot/10 hang co song song va cung tuong, khong dung quan tot co vua.
- supabase-schema.sql: cau truc database, quyen truy cap, kiem tra luat tren server va RPC ghep/ket thuc van.
- Che do online dung Supabase Auth an danh, PostgreSQL va Realtime Presence; co chat nhanh va chat tu go toi da 280 ky tu, heartbeat server xac nhan doi thu mat ket noi sau 30 giay va nut tai dau.

Giao dien duoc thiet ke theo phong cach san game co tuong hien dai (xanh dam, vang am, the phong), lay cam hung chung tu trai nghiem co online; khong sao chep logo/anh/nhan dien thuong hieu Ziga.

1. TAO DATABASE SUPABASE
1) Vao https://supabase.com/ va dang nhap.
2) Tao mot project moi, dat mat khau database va chon khu vuc gan nguoi choi.
3) Mo SQL Editor > New query.
4) Mo file supabase-schema.sql, copy toan bo noi dung, dan vao SQL Editor va bam Run. Neu project da tao truoc do, chay lai file nay de cap nhat database.
5) Vao Authentication > Sign In / Providers (hoac Providers):
   - Bat Anonymous Sign-Ins de choi online bang tai khoan khach.
   - Bat Email provider de dang ky/dang nhap bang email va mat khau.
   - Neu bat xac nhan email, cau hinh Site URL va cac Redirect URLs cho dia chi trang web dang dung.
6) Vao Project Settings > API (hoac Data API), sao chep Project URL va anon/publishable key.

2. NOI TRANG WEB VOI DATABASE
Trang hien da duoc cau hinh voi Project URL va publishable key trong KyDai-CoTuong.html. Neu dung project Supabase khac, thay hai gia tri SUPABASE_URL va SUPABASE_ANON_KEY bang Project URL va anon/publishable key cua project do. KHONG dan service_role key vao HTML.

3. CHAY THU
- Mo trang qua localhost hoac deploy len hosting HTTPS.
- Mo trang trong hai trinh duyet/thiet bi khac nhau.
- Thiet bi 1: chon Choi voi ban be > Tao phong, gui ma phong/duong dan co ma cho nguoi thu hai.
- Ca hai nguoi nhan "San sang" de bat dau. Nuoc di dong bo qua Realtime; moi luot co 60 giay.
- Nhan "Dang nhap / Dang ky" o khu vuc tai khoan: dang ky tu tai khoan khach se nang cap va giu nguyen dinh danh hien tai. Neu Supabase yeu cau xac nhan email, hay xac nhan truoc khi dang nhap.
- Dang nhap vao tai khoan khac se thay the dinh danh khach hien tai; phong gan voi tai khoan khach khong duoc chuyen sang tai khoan moi. Dang xuat se tao tai khoan khach moi neu Anonymous Sign-Ins dang bat.
- Neu hien "gioi han gui email", kiem tra hop thu den/thu rac truoc khi thu lai. Supabase gioi han dich vu email mac dinh o muc 2 email moi gio cho ca project; co the cho han muc tu dat lai hoac cau hinh SMTP rieng trong Supabase.
- Het gio hoac roi ban khi van dang dien ra se bi xu thua va ket qua duoc dong bo cho doi thu.
- Luat co tuong chan tuong doi mat; lap the 3 lan xu ly chieu lien tuc va duoi bat cung mot quan (ben vi pham mot phia bi xu thua).
- Khi mot the co lap den lan thu hai, trang canh bao truoc; neu lap tiep, he thong moi xu ly ket qua theo luat lap the.
- Nhan dien duoi bat hien tai chi bao phu mau cung mot quan vua di co the bat cung mot muc tieu trong ca chu ky lap; chua thay the day du quy tac trong tai cho moi tinh huong tranh chap.
- Co the dung hai cua so rieng tu de test nhanh.

4. DEPLOY
Dat cac tep KyDai-CoTuong.html, manifest.json, KyDai-icon.svg va sw.js cung thu muc khi deploy.
Co the dua ca thu muc len hosting HTTPS (Netlify, GitHub Pages, Vercel). PWA va service worker chi hoat dong tren HTTPS hoac localhost.

5. KIEM THU
- Cai Node.js, mo PowerShell tai thu muc du an va chay: node --test tests\engine.test.cjs
- Bo test kiem tra luat, ky hieu, xem lai, hash/search, cac nuoc sach khai cuoc, lap the va canh bao, Supabase Auth, dong bo RPC ket qua online, an/hien tao phong va chat tu go an toan, de nghi hoa va canh bao.

LUU Y KY THUAT & BAO MAT
- Online chi hoat dong sau khi dien Supabase URL/key va chay SQL schema.
- Anonymous Auth tao dinh danh tam theo trinh duyet; xoa du lieu trinh duyet co the mat kha nang nhan lai phong cu.
- RLS gioi han doc chi tiet cho thanh vien; san cong khai chi tra ma/ten phong cho RPC list_xiangqi_lobby. Sau khi cap nhat schema, chay lai toan bo supabase-schema.sql.
- Cac ham sinh/kiem tra nuoc di chi duoc goi boi trigger/RPC phia server; schema thu hoi ro quyen UPDATE cu tren cot over de tranh quyen cot cu con sot sau migration.
- Trigger server phat lai lich su, kiem tra nuoc di/ket qua tren server, dung luot va thoi gian. Client chi duoc cap nhat nuoc di/loi xin hoa; dau hang, het gio va dong y hoa di qua RPC finish_xiangqi_room.
- RPC heartbeat_xiangqi_room va claim_xiangqi_disconnect xac nhan mat ket noi bang moc thoi gian DB; Presence chi hien thi trang thai ket noi, khong tu minh quyet dinh ket qua.
- RPC rematch_xiangqi_room tao mot phong moi cho cung hai nguoi choi, tranh tao hai phong khi ca hai bam tai dau gan dong thoi.
- Khi mot nguoi roi phong, phong duoc reset thanh cho doi cho nguoi con lai; khi ca hai ghe trong, server xoa phong. Tin nhan chat bi xoa khi co nguoi roi hoac nguoi moi vao ghe, nen nguoi moi khong doc duoc lich su cu.
- Chat online cho cac cau/emoji nhanh hoac noi dung tu go toi da 280 ky tu; gioi han moi nguoi gui moi 1,5 giay, chi thanh vien phong doc duoc va server giu toi da 100 tin moi phong. Tin nhan hien thi bang text, khong chay HTML.
- Sau moi thay doi bao mat SQL, chay lai toan bo supabase-schema.sql trong SQL Editor truoc khi cap nhat trang web. Can kiem tra lai tren project Supabase that; test Node khong thay the duoc buoc nay.
- Khong dua mat khau database hoac service_role key vao HTML.
- Supabase SDK duoc tai tu jsDelivr, can internet de dung online. Neu CDN bi chan thi online khong hoat dong; phan choi local van co the su dung.
