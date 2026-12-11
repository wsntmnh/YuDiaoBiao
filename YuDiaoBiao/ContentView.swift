import SwiftUI
import UIKit
import Vision
import WebKit

/// 荣威预调表：内嵌 WKWebView 打开腾讯文档表格，登录在本 App 里完成。
///
/// 打开默认进手机版（手机版编辑顺手）。手机版登录页
/// （login-mobile.html）根本没有二维码，点微信登录只会跳到
/// 微信小程序中转页（wxmpurl.cn），再点就进了微信，文档直接在
/// 微信里打开，回不来。所以打开时如果还没登录，会自动切到电脑版，
/// 腾讯就会给电脑版登录框，里面有扫码二维码；微信登录只用扫码，
/// 不跳微信 App。登录后点底栏“手机版”切回手机版编辑
/// （UA 切回默认，重新加载，登录态存在网页 Cookie 里，不会掉登录）。
///
/// 电脑版登录框里的二维码内嵌在 iframe 里（open.weixin.qq.com），
/// 主页面地址一直是 docs.qq.com，所以轮询查 iframe 来判断扫码页。
/// iframe 是跨域的，主页面 JS 够不着里面的二维码图片，
/// 保存二维码改成：给网页截图，用 Vision 找二维码、裁出来再存相册。
/// weixin:// 和 wxmpurl.cn 一律在网页里拦下，微信登录只走扫码。
///
/// 显示区域：顶栏（标题）和底栏平时都藏起来，表格多看几行。
/// 右下角留一个“显示”按钮，点它顶栏底栏就出来，底栏里点“隐藏”
/// 就再藏起来。网页里的腾讯文档顶栏（“APP内打开”那一行）和
/// 底部的浮动按钮（AI 按钮、编辑工具条）也跟着一起藏 / 一起出来，
/// 用注入的 JS 找到再隐藏；底部的表格切换栏（发运 / 移库…）不动。
/// 网页顶部留出状态栏的位置，顶栏不会被刘海 / 灵动岛盖住。
/// 注意：不用 NavigationStack。导航栏即使隐藏也会占掉一块地方，
/// 让网页顶栏上面多出一大块空白；顶栏和底栏直接用 SwiftUI 写，
/// 显示 / 隐藏自己控制。
let documentURL = URL(string: "https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2")!

/// 电脑版 Safari UA：让腾讯给电脑版页面，登录框里才有扫码二维码。
let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

/// 藏 / 显示网页里的顶栏和底部浮动按钮。
/// 顶栏：按“APP内打开”按钮文字找到那一行，再往上找到高度像顶栏
/// 的祖先元素；找不到就什么都不做，不会动表格。
/// 底部浮动按钮（AI 按钮、编辑工具条）：它们是贴在底部上方、
/// 盖在表格上的浮动控件。采样底部区域的点，往上找 fixed 或
/// absolute 的小控件（absolute 的还要带按钮 / 图标、避免藏到
/// 表格单元格）；再按文字 “AI” 单独找 AI 按钮。底部的表格切换栏
/// （发运 / 移库…）在最底下，不动它。状态存在 window.__ydbTopHidden /
/// window.__ydbBottomHidden 里，Swift 每秒调一次 apply 补上。
let chromeScript = """
(function () {
  // 找包含某段文字的最小元素（文字可能被拆到几个子元素里，
  // contains(text(), ...) 认不到，用 contains(., ...) 再挑最小的）。
  window.__ydbFindTextEl = function (txt) {
    try {
      var r = document.evaluate("//*[contains(., '" + txt + "')]", document, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
      if (!r || r.snapshotLength === 0) return null;
      var best = null, bestArea = Infinity;
      for (var i = 0; i < r.snapshotLength; i++) {
        var el = r.snapshotItem(i);
        var b = el.getBoundingClientRect();
        var area = b.width * b.height;
        if (area > 0 && area < bestArea) { bestArea = area; best = el; }
      }
      return best;
    } catch (e) { return null; }
  };
  window.__ydbTopHidden = true;
  // 1.2.3 证实了：隐藏关掉，手机版就能正常显示——白页是藏
  // 出来的。元凶很可能是 __ydbFindTopBar：它从那行字往上找
  // 一个“条形”祖先，页面加载中根容器一时很矮（高 < 110、
  // 在顶部、够宽）就被它认成顶栏，藏掉还缓存起来，表格就
  // 渲染进了一个藏起来的根里，整页变白。1.2.4 不再用它找条
  // 形祖先、不再缓存，顶栏只按 id 收那条 42 高的推广横幅。
  window.__ydbHideEnabled = true;
  window.__ydbTopBar = null;
  window.__ydbFindTopBar = function () {
    try {
      var el = window.__ydbFindTextEl('APP内打开');
      if (!el) return null;
      var p = el;
      for (var k = 0; k < 6 && p; k++) {
        var b = p.getBoundingClientRect();
        if (b.height >= 30 && b.height <= 110 && b.top < 160 && b.width > window.innerWidth * 0.5) return p;
        p = p.parentElement;
      }
      return null;
    } catch (e) { return null; }
  };
  window.__ydbApplyTopHidden = function () {
    if (window.__ydbHideEnabled === false) return;
    // 只按 id 收那条推广横幅，不再找“条形”祖先、不再缓存。
    // 加载中根容器一时很矮会被误认成顶栏，藏掉就整页变白。
    window.__ydbCollapseTopHeader();
    // 也做到 iframe 里一份。
    window.__ydbPropagate('__ydbApplyTopHidden');
  };
  // 把同一个操作也做到同源的 iframe 里（编辑器可能装在 iframe 里，
  // 主页面那份代码看不到它）。跨域的 iframe 会抛错，直接跳过。
  // 往下传，不往上传，不会死循环。
  window.__ydbPropagate = function (fnName, arg) {
    try {
      var frs = window.frames;
      for (var i = 0; i < frs.length; i++) {
        try {
          var f = frs[i];
          if (f && typeof f[fnName] === 'function') f[fnName](arg);
        } catch (e) {}
      }
    } catch (e) {}
  };
  // 把一个元素写成一行短字（标签.类名，宽x高@top，再跟两层祖先），
  // 诊断里用，类名太长就截掉，免得弹窗塞不下。
  window.__ydbDescribe = function (el) {
    try {
      var one = function (e) {
        var s = e.tagName.toLowerCase();
        if (e.className && typeof e.className === 'string' && e.className) {
          s += '.' + e.className.split(' ').join('.').substring(0, 40);
        }
        if (e.id) s += '#' + String(e.id).substring(0, 20);
        var b = e.getBoundingClientRect();
        s += ' ' + Math.round(b.width) + 'x' + Math.round(b.height) + '@' + Math.round(b.top);
        return s;
      };
      var s = one(el);
      var p = el.parentElement, chain = [];
      for (var i = 0; i < 2 && p && p !== document.body; i++) {
        chain.push(one(p));
        p = p.parentElement;
      }
      if (chain.length) s += ' < ' + chain.join(' < ');
      return s;
    } catch (e) { return '?'; }
  };
  // 诊断：回一串文字，说明当前页面里到底有什么（iframe 几个、
  // “APP内打开”在不在、顶栏行找没找到、底部按钮找到几个）。
  window.__ydbDiagnose = function () {
    try {
      var out = [];
      out.push('iframe 数: ' + window.frames.length);
      var r = document.evaluate("//*[contains(text(), 'APP内打开')]", document, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
      out.push('APP内打开: ' + (r && r.snapshotLength > 0 ? '有' : '无'));
      var tel = null;
      try { tel = window.__ydbFindTextEl ? window.__ydbFindTextEl('APP内打开') : null; } catch (e) {}
      out.push('顶栏字: ' + (tel ? window.__ydbDescribe(tel) : '无'));
      // 顶栏链：用 XPath 直接找“APP内打开”那行字（藏起来了也找
      // 得到），报它往上三层祖先，看看顶栏那条到底是哪一层。
      var chainTxt = '无';
      try {
        var xr = document.evaluate("//*[contains(text(), 'APP内打开')]", document, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
        if (xr && xr.snapshotLength > 0) {
          var xel = xr.snapshotItem(0), parts = [];
          var p = xel;
          for (var ci = 0; ci < 4 && p && p !== document.body; ci++) {
            parts.push(window.__ydbDescribe(p));
            p = p.parentElement;
          }
          chainTxt = parts.join(' < ');
        }
      } catch (e) { chainTxt = '?'; }
      out.push('顶栏链: ' + chainTxt);
      var bar = null;
      try { bar = window.__ydbFindTopBar ? window.__ydbFindTopBar() : null; } catch (e) {}
      out.push('顶栏行: ' + (bar ? ('找到，高 ' + Math.round(bar.getBoundingClientRect().height)) : '没找到'));
      var bars = [];
      try { bars = window.__ydbFindBottomBars ? window.__ydbFindBottomBars() : []; } catch (e) {}
      out.push('底部按钮: 找到 ' + bars.length + ' 个');
      var hit = null;
      try { hit = document.elementFromPoint(window.innerWidth * 0.5, window.innerHeight * 0.95); } catch (e) {}
      out.push('底部命中: ' + (hit ? window.__ydbDescribe(hit) : '无'));
      out.push('页面高: ' + Math.round(document.body ? document.body.scrollHeight : 0) + '，视口高: ' + Math.round(window.innerHeight));
      return out.join('\\n');
    } catch (e) { return '诊断失败: ' + e; }
  };
  window.__ydbSetTopHidden = function (h) {
    window.__ydbTopHidden = !!h;
    window.__ydbApplyTopHidden();
    window.__ydbPropagate('__ydbSetTopHidden', !!h);
  };
  // 手机版顶栏区：诊断报上来了，那行字是个推广横幅，id 是
  // promotion-top-banner（button.dui-m-button.app-promotion-
  // top-banner-bu…，外面是 div.app-promotion-top-banner-
  // wrapper，再外面是 div.banner-show#promotion-top-banner）。
  // 现在按 id 收整条横幅，最准，就是这一条，不再往上收祖先。
  // 另外加一道保险：页面还没铺开（body 几乎没高度）时先不
  // 动——这时守线看不到结构，收什么都可能收错；等加载完再收。
  window.__ydbCollapseTopHeader = function () {
    try {
      // 先处理“显示”：无条件把横幅恢复出来，哪怕页面现在是
      // 白的（高 0）也要恢复，否则白页后点“显示”救不回来。
      var banner = document.getElementById('promotion-top-banner');
      if (!window.__ydbTopHidden) {
        if (banner) banner.style.display = '';
        return;
      }
      // “藏”才走这道保险：页面还没铺开时先不动，等加载完再收。
      if (!document.body || document.body.scrollHeight < 100) return;
      // 只按 id 收横幅，不再用 XPath 找那行字——XPath 全文档
      // 扫一遍很重，每秒跑一次可能拖垮页面渲染；横幅里本来
      // 就包着那行字，收横幅就够了。
      if (banner) banner.style.display = 'none';
    } catch (e) {}
  };

  window.__ydbBottomHidden = true;
  window.__ydbBottomBars = [];
  window.__ydbFindBottomBars = function () {
    try {
      var vh = window.innerHeight, vw = window.innerWidth;
      var seen = [];
      var add = function (el) { if (el && seen.indexOf(el) === -1) seen.push(el); };
      var isTabBar = function (t) {
        return t.indexOf('发运') !== -1 || t.indexOf('移库') !== -1 || t.indexOf('数据') !== -1;
      };
      var inBottom = function (r) {
        // 底部按钮贴在屏幕最底边，底边可以到视口底（1.02），别卡在 0.97。
        return r.height >= 20 && r.height <= 150 && r.top >= vh * 0.5 && r.bottom <= vh * 1.02 && r.width < vw * 0.98;
      };
      // 零、AI 按钮：直接找文字是 AI 的按钮。
      var btns = document.querySelectorAll('button, [role="button"], a');
      for (var b = 0; b < btns.length; b++) {
        var btn = btns[b];
        var label = (btn.textContent || '').trim();
        var al = (btn.getAttribute('aria-label') || '') + ' ' + (btn.getAttribute('title') || '');
        if (label === 'AI' || al.indexOf('AI') !== -1) {
          var rb = btn.getBoundingClientRect();
          if (inBottom(rb) && !isTabBar(label)) { add(btn); continue; }
          var pb = btn.parentElement;
          for (var kb = 0; kb < 4 && pb && pb !== document.body; kb++) {
            if (inBottom(pb.getBoundingClientRect())) { add(pb); break; }
            pb = pb.parentElement;
          }
        }
      }
      // 一、采样底部区域的点，往上找 fixed / sticky / absolute 的小控件。
      // 采样点要探到最底边（0.97 / 0.99），AI 按钮和工具条都贴在底边。
      var ys = [0.62, 0.7, 0.78, 0.86, 0.93, 0.97, 0.99];
      var xs = [0.05, 0.08, 0.25, 0.4, 0.55, 0.7, 0.85, 0.95];
      for (var i = 0; i < ys.length; i++) {
        for (var j = 0; j < xs.length; j++) {
          var el = document.elementFromPoint(vw * xs[j], vh * ys[i]);
          if (!el) continue;
          var p = el;
          for (var k = 0; k < 8 && p && p !== document.body; k++) {
            // 先看这一层是不是装了多个图标的工具条容器（不管它定没定位）。
            var rp0 = p.getBoundingClientRect();
            if (inBottom(rp0) && !isTabBar(p.textContent || '')) {
              var nC0 = p.querySelectorAll('button, [role="button"], svg, img').length;
              if (nC0 >= 3) { add(p); break; }
            }
            var pos = getComputedStyle(p).position;
            if (pos === 'fixed' || pos === 'sticky') {
              var r = p.getBoundingClientRect();
              if (inBottom(r) && !isTabBar(p.textContent || '')) add(p);
              break;
            }
            if (pos === 'absolute') {
              var r2 = p.getBoundingClientRect();
              if (inBottom(r2)) {
                var hasControl = p.querySelector('button, svg, img') !== null;
                var txt = (p.textContent || '').trim();
                if ((hasControl || txt === 'AI') && !isTabBar(txt)) { add(p); break; }
              }
            }
            p = p.parentElement;
          }
        }
      }
      // 二、按文字 “AI” 单独找 AI 按钮（XPath 兜底）。
      var ai = document.evaluate("//*[normalize-space(text())='AI']", document, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
      for (var m = 0; ai && m < ai.snapshotLength; m++) {
        var q = ai.snapshotItem(m);
        for (var n = 0; n < 5 && q && q !== document.body; n++) {
          var rb2 = q.getBoundingClientRect();
          if (inBottom(rb2) && rb2.width <= 200) {
            add(q);
            break;
          }
          q = q.parentElement;
        }
      }
      // 三、编辑工具条：底部区域里装了多个按钮 / 图标的小容器。
      // （不管它是 fixed / sticky / absolute 还是跟随页面排布，
      // 只要里面有多个按钮 / 图标 / 图片、又在底部区域，就是浮动工具条。）
      var ctrls = document.querySelectorAll('button, [role="button"], svg, img');
      for (var bi = 0; bi < ctrls.length; bi++) {
        var ctrl = ctrls[bi];
        if (!inBottom(ctrl.getBoundingClientRect())) continue;
        if (isTabBar(ctrl.textContent || '')) continue;
        var q = ctrl;
        for (var kq = 0; kq < 4 && q && q !== document.body; kq++) {
          var rq = q.getBoundingClientRect();
          if (inBottom(rq)) {
            var nCtrl = q.querySelectorAll('button, [role="button"], svg, img').length;
            if (nCtrl >= 3 && !isTabBar(q.textContent || '')) { add(q); break; }
          }
          q = q.parentElement;
        }
      }
      // 四、兜底：密密地探底部 10% 的点，凡是没字（只有图标）或
      // 是 “AI”、又小、又在底部、不是表格切换栏 / 行号 / 数据格
      // 的，都当浮动按钮收掉。空的数据格是静止的、又没图标，
      // 不会认到它。
      var ys4 = [0.92, 0.95, 0.98];
      var xs4 = [0.05, 0.15, 0.3, 0.5, 0.7, 0.85, 0.95];
      for (var i4 = 0; i4 < ys4.length; i4++) {
        for (var j4 = 0; j4 < xs4.length; j4++) {
          var el4 = document.elementFromPoint(vw * xs4[j4], vh * ys4[i4]);
          if (!el4) continue;
          var p4 = el4;
          for (var k4 = 0; k4 < 6 && p4 && p4 !== document.body; k4++) {
            var r4 = p4.getBoundingClientRect();
            if (r4.top >= vh * 0.85 && r4.height >= 20 && r4.height <= 150 && r4.width < vw * 0.98) {
              var t4 = (p4.textContent || '').trim();
              if (isTabBar(t4)) break;
              if (/^\\d+$/.test(t4)) break;
              if (t4.length > 20) break;
              var pos4 = getComputedStyle(p4).position;
              var hasIcon4 = p4.querySelector('button, svg, img, [role="button"]') !== null;
              if (t4 === '' || t4 === 'AI') {
                if (pos4 === 'fixed' || pos4 === 'sticky' || pos4 === 'absolute' || hasIcon4 || t4 === 'AI') {
                  add(p4);
                  break;
                }
              } else {
                break;
              }
            }
            p4 = p4.parentElement;
          }
        }
      }
      // 五、工具条：底部区域里，子元素里有多个“图标样”小方块
      // （宽高都在 16~60、近似正方形、没字或只有一两个字）的
      // 容器。1.1.8 的诊断证实手机版底部一个都认不到——那排
      // 图标很可能不是 button / svg / img 标签，所以这次按
      // 尺寸认，不管它是什么标签。图标可能包了一层，往里看一层。
      var allEls = document.querySelectorAll('div, section, nav, footer, ul');
      for (var ci = 0; ci < allEls.length; ci++) {
        var cand = allEls[ci];
        var rc = cand.getBoundingClientRect();
        if (!inBottom(rc)) continue;
        if (isTabBar(cand.textContent || '')) continue;
        var icons = 0;
        var kids = cand.children;
        for (var ki = 0; ki < kids.length; ki++) {
          var kd = kids[ki];
          var kr = kd.getBoundingClientRect();
          var kt = (kd.textContent || '').trim();
          var iconLike = kr.width >= 16 && kr.width <= 60 && kr.height >= 16 && kr.height <= 60 && kt.length <= 2;
          if (iconLike) { icons++; continue; }
          var gkids = kd.children;
          for (var gi = 0; gi < gkids.length; gi++) {
            var gd = gkids[gi];
            var gr = gd.getBoundingClientRect();
            var gt = (gd.textContent || '').trim();
            if (gr.width >= 16 && gr.width <= 60 && gr.height >= 16 && gr.height <= 60 && gt.length <= 2) { icons++; break; }
          }
        }
        if (icons >= 3) add(cand);
      }
      return seen;
    } catch (e) { return []; }
  };
  window.__ydbApplyBottomHidden = function () {
    if (window.__ydbHideEnabled === false) return;
    var cached = window.__ydbBottomBars || [];
    var grps = [];
    try {
      grps = document.querySelectorAll('[class*="action-button-group_"]');
    } catch (e) {}
    // 先处理“显示”：把缓存和现查到的全部恢复出来、清空缓存，
    // 哪怕页面现在是白的也要恢复，否则白页后点“显示”救不回来。
    if (!window.__ydbBottomHidden) {
      for (var ri = 0; ri < cached.length; ri++) {
        if (document.contains(cached[ri])) cached[ri].style.display = '';
      }
      for (var rj = 0; rj < grps.length; rj++) {
        grps[rj].style.display = '';
      }
      window.__ydbBottomBars = [];
      window.__ydbPropagate('__ydbApplyBottomHidden');
      return;
    }
    // “藏”才走这道保险：页面还没铺开时先不动——加载中容器的
    // 尺寸会变，认法可能把大容器认成底部按钮，藏掉就整页变白。
    if (!document.body || document.body.scrollHeight < 100) return;
    // 轻量收法：直接按类名找底部那排工具条的容器（1.2.3 诊断
    // 量过：div.action-button-group_action-button-group_，
    // 440x68，AI 按钮和 5 个图标都在它里面），一次 querySelector
    // 就够了。不再每秒跑 elementFromPoint 采样和全文档 div 扫
    // 描——那套重认法每秒逼页面反复排版，可能是白页的真凶。
    // 认法函数 __ydbFindBottomBars 只留给点版本号时的诊断用。
    // 每轮只用现查的结果，不再往永久缓存里并——藏掉的元素量
    // 出来是 0 高，永远过“高 ≤100”的筛选，缓存会把一次认错
    // 变成永久。
    var all = [];
    for (var gi = 0; gi < grps.length; gi++) {
      if (all.indexOf(grps[gi]) === -1) all.push(grps[gi]);
    }
    all = all.filter(function (el) { return document.contains(el); });
    // 已经藏起来的就跳过，不量尺寸也不写样式：量尺寸会逼页面
    // 重新排版，每秒量一次是加载变慢的原因之一；它们已经是
    // 想要的状态，不用再动。
    all = all.filter(function (el) { return el.style.display !== 'none'; });
    // 只藏小东西（高 <= 100），大容器一律不碰，免得收错整页。
    all = all.filter(function (el) { return el.getBoundingClientRect().height <= 100; });
    window.__ydbBottomBars = all;
    for (var j = 0; j < all.length; j++) {
      all[j].style.display = 'none';
    }
    // 也做到 iframe 里一份。
    window.__ydbPropagate('__ydbApplyBottomHidden');
  };
  window.__ydbSetBottomHidden = function (h) {
    window.__ydbBottomHidden = !!h;
    window.__ydbApplyBottomHidden();
    window.__ydbPropagate('__ydbSetBottomHidden', !!h);
  };
  // 自动粘贴已取消（1.4.3）：双击不再自动粘常用字，改成
  // 手动点底栏“粘贴”按钮去粘。这里不再监听双击。
  // 这一帧自己先藏一次，再每 3 秒补一次，免得只靠主页面定时器
  // （跨域 iframe 收不到主页面那份）。能读到顶层窗口的状态
  // 就跟它走（同源 iframe 点“显示”也能回来），读不到就用
  // 自己的（默认藏起来）。3 秒够了：新出现的控件晚 3 秒再藏
  // 不影响编辑；1 秒一跑又逼页面反复排版，加载和滚动都变慢。
  // 切到后台时不跑，回来再说。
  try {
    window.__ydbApplyTopHidden();
    window.__ydbApplyBottomHidden();
    setInterval(function () {
      try {
        if (document.hidden) return;
        try {
          if (typeof window.top.__ydbTopHidden === 'boolean') window.__ydbTopHidden = window.top.__ydbTopHidden;
          if (typeof window.top.__ydbBottomHidden === 'boolean') window.__ydbBottomHidden = window.top.__ydbBottomHidden;
        } catch (e) {}
        window.__ydbApplyTopHidden();
        window.__ydbApplyBottomHidden();
      } catch (e) {}
    }, 3000);
  } catch (e) {}
})();
"""

final class WebViewModel: NSObject, ObservableObject {
    let webView: WKWebView
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var showWeChatTip = false
    @Published var showMobileLoginTip = false
    @Published var qrSaveMessage: String?
    @Published var useDesktopUA = false
    @Published var barsVisible = false
    /// 键盘是不是弹出来了（正在编辑格子）。键盘弹起时网页顶栏
    /// 往下放回 0，不再往上贴，不然顶上的确定/撤回点不着。
    @Published var isKeyboardVisible = false
    // 手机版和电脑版顶部的上移量各记各的，互不影响，存在手机里。
    // 两个模式的页面顶上结构不一样，一个数调不好两个，只能分开调。
    @Published var mobileTopOffset: CGFloat = {
        UserDefaults.standard.object(forKey: "ydb_mobile_top_offset") != nil
            ? CGFloat(UserDefaults.standard.double(forKey: "ydb_mobile_top_offset")) : -55
    }() {
        didSet { UserDefaults.standard.set(mobileTopOffset, forKey: "ydb_mobile_top_offset") }
    }
    @Published var desktopTopOffset: CGFloat = {
        UserDefaults.standard.object(forKey: "ydb_desktop_top_offset") != nil
            ? CGFloat(UserDefaults.standard.double(forKey: "ydb_desktop_top_offset")) : -15
    }() {
        didSet { UserDefaults.standard.set(desktopTopOffset, forKey: "ydb_desktop_top_offset") }
    }
    /// 当前模式的顶部上移量（负数是往上贴）。
    var currentTopOffset: CGFloat { useDesktopUA ? desktopTopOffset : mobileTopOffset }
    // 常用字：反复要填的字（比如人名），存在手机里；点一个
    // 设成当前要粘的，双击表格格子就把这个粘进编辑框。
    @Published var commonPhrases: [String] = UserDefaults.standard.stringArray(forKey: "ydb_common_phrases") ?? [] {
        didSet { UserDefaults.standard.set(commonPhrases, forKey: "ydb_common_phrases") }
    }
    @Published var currentPhrase: String? = UserDefaults.standard.string(forKey: "ydb_current_phrase") {
        didSet {
            if let p = currentPhrase { UserDefaults.standard.set(p, forKey: "ydb_current_phrase") }
            else { UserDefaults.standard.removeObject(forKey: "ydb_current_phrase") }
        }
    }
    @Published var showSettings = false
    /// 新建一个常用字：去重、去空白，建好就设成当前要粘的那个。
    func addCommonPhrase(_ phrase: String) {
        let p = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return }
        if !commonPhrases.contains(p) { commonPhrases.append(p) }
        currentPhrase = p
    }
    func deleteCommonPhrase(at offsets: IndexSet) {
        let removed = offsets.map { commonPhrases[$0] }
        commonPhrases.remove(atOffsets: offsets)
        if let cur = currentPhrase, removed.contains(cur) {
            currentPhrase = commonPhrases.first
        }
    }
    /// 点一个常用字：设成当前要粘的。
    func selectCommonPhrase(_ phrase: String) {
        currentPhrase = phrase
    }
    /// 手动粘贴：点底栏“粘贴”按钮，把当前常用字插进编辑框。
    /// 还没建常用字就打开设置页去建一个。
    /// 按钮连点也不怕：1 秒内只粘一次，上一次还没粘完
    /// （3 次重试还没跑完）也不再开一次。
    private var lastPasteRequest = Date.distantPast
    private var pasteInProgress = false
    func pasteCurrentPhrase() {
        let now = Date()
        if now.timeIntervalSince(lastPasteRequest) < 1.0 { return }
        if pasteInProgress { return }
        lastPasteRequest = now
        guard let phrase = currentPhrase, !phrase.isEmpty else {
            showSettings = true
            return
        }
        pasteInProgress = true
        attemptInsert(phrase, attempt: 1)
    }
    /// 第 1 次等 0.6 秒让编辑框出来，之后每次再等 0.6 秒，最多试 3 次。
    private func attemptInsert(_ text: String, attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.insertTextIntoEditor(text, attempt: attempt)
        }
    }
    /// 粘贴失败的诊断（弹出来给用户截图发我）。
    @Published var pasteDiagnose: String?
    /// 把常用字插进编辑框，再确认保存（回车 + 失焦），让格子
    /// 真正存下这个值。编辑框不只看当前焦点：焦点元素先试，
    /// 再试页面里所有输入框 / 可编辑区（有的编辑框是 0 尺寸的
    /// 隐藏输入框，只看得见的会漏掉）；插完要回读确认字真的
    /// 进去了才算成，没确认就换下一个接着试；3 次都插不上
    /// 就把诊断弹出来。
    private func insertTextIntoEditor(_ text: String, attempt: Int) {
        guard let data = try? JSONSerialization.data(withJSONObject: text, options: []),
              let jsText = String(data: data, encoding: .utf8) else { return }
        let js = """
        (function(){
          try {
          var text = \(jsText);
          function setInputValue(el, val) {
            try {
              var proto = el.tagName === 'TEXTAREA' ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
              var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
              setter.call(el, val);
            } catch (err) {
              el.value = val;
            }
            el.dispatchEvent(new Event('input', {bubbles:true}));
            el.dispatchEvent(new Event('change', {bubbles:true}));
          }
          function getValue(el) {
            var tag = (el.tagName || '').toUpperCase();
            if (tag === 'INPUT' || tag === 'TEXTAREA') return el.value || '';
            if (el.isContentEditable) return el.textContent || '';
            return '';
          }
          function insertInto(el) {
            var tag = (el.tagName || '').toUpperCase();
            if (tag === 'INPUT' || tag === 'TEXTAREA') {
              try {
                var cur = el.value || '';
                var s = (el.selectionStart == null) ? cur.length : el.selectionStart;
                var e = (el.selectionEnd == null) ? cur.length : el.selectionEnd;
                var nv = cur.slice(0, s) + text + cur.slice(e);
                setInputValue(el, nv);
                try { el.setSelectionRange(s + text.length, s + text.length); } catch (err) {}
              } catch (err) {
                setInputValue(el, (el.value || '') + text);
              }
              return true;
            }
            if (el.isContentEditable) {
              try { document.execCommand('insertText', false, text); return true; } catch (err) { return false; }
            }
            return false;
          }
          function verify(el) {
            try { return getValue(el).indexOf(text) >= 0; } catch (err) { return false; }
          }
          function commit(el) {
            try {
              el.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true, cancelable:true}));
              el.dispatchEvent(new KeyboardEvent('keyup', {key:'Enter', bubbles:true, cancelable:true}));
            } catch (err) {}
            try { el.blur(); } catch (err) {}
          }
          function desc(el) {
            if (!el) return 'none';
            var c = '';
            try { c = (el.className || '').toString(); } catch (err) {}
            var id = el.id || '';
            return (el.tagName || '?') + (id ? '#' + id : '') + (c ? '.' + c.slice(0,40) : '');
          }
          var cands = [];
          var ae = document.activeElement;
          if (ae) cands.push(ae);
          var els = document.querySelectorAll('input, textarea, [contenteditable]');
          for (var i = 0; i < els.length; i++) {
            if (cands.indexOf(els[i]) < 0) cands.push(els[i]);
          }
          var tried = [];
          for (var j = 0; j < cands.length; j++) {
            var el = cands[j];
            tried.push(desc(el));
            if (insertInto(el) && verify(el)) {
              (function(target){ setTimeout(function(){ commit(target); }, 300); })(el);
              return 'ok:' + desc(el);
            }
          }
          var total = document.querySelectorAll('input, textarea, [contenteditable]').length;
          return 'fail ae=' + desc(ae) + ' editables=' + total + ' tried=[' + tried.slice(0,5).join('|') + ']';
          } catch (err) {
            return 'fail js-error ' + (err && err.message ? err.message : err);
          }
        })()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            // evaluateJavaScript 的回调不保证在主线程，包一层 main
            // 再去改 @Published 状态，不然可能闪退。
            DispatchQueue.main.async {
                guard let self = self else { return }
                let s = result as? String ?? ""
                if s.hasPrefix("ok:") {
                    self.pasteInProgress = false
                    return
                }
                if attempt < 3 {
                    self.attemptInsert(text, attempt: attempt + 1)
                } else {
                    // 3 次都插不进去，弹诊断出来，截图发给我再调。
                    self.pasteInProgress = false
                    self.pasteDiagnose = "粘贴没粘上。\n要粘的字：" + text + "\n" + s
                }
            }
        }
    }
    private var tipDismissed = false
    private var qrPollTimer: Timer?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.addUserScript(
            WKUserScript(source: chromeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        // 网页顶部不要再加一次安全区内边距：网页框已经在状态栏下面了，
        // 再加一次会让顶栏下面多出一大块空白。
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // 默认手机版 UA（不设置 customUserAgent），打开就直接进手机版。
        // 以前没登录会自动切电脑版扫码，现在不自动切了：要登录就
        // 点底栏“电脑版”过去扫，登录完再点“手机版”回来。
        loadDocument()
        // 键盘弹起/收起：编辑格子时网页顶栏放回 0，不然顶上的
        // 确定/撤回点不着；键盘收了再贴回调好的上移量。
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillShow),
            name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillHide),
            name: UIResponder.keyboardWillHideNotification, object: nil)
        // 登录框是点出来的，不会触发页面加载完成，所以轮询查登录状态。
        qrPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkLoginState()
        }
    }

    @objc private func keyboardWillShow() {
        if !isKeyboardVisible { isKeyboardVisible = true }
    }

    @objc private func keyboardWillHide() {
        if isKeyboardVisible { isKeyboardVisible = false }
    }

    deinit {
        qrPollTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    func loadDocument() {
        errorMessage = nil
        isLoading = true
        webView.load(URLRequest(url: documentURL))
    }

    func reload() {
        errorMessage = nil
        webView.reload()
    }

    /// 电脑版 / 手机版切换：改 UA 后重新加载，登录态存在 Cookie 里不会掉。
    func toggleUserAgent() {
        useDesktopUA.toggle()
        webView.customUserAgent = useDesktopUA ? desktopUserAgent : nil
        reload()
    }

    /// 顶栏和底栏一起显示 / 隐藏；网页里的腾讯文档顶栏和底部浮动按钮也跟着一起。
    func setBarsVisible(_ visible: Bool) {
        barsVisible = visible
        webView.evaluateJavaScript("window.__ydbSetTopHidden && window.__ydbSetTopHidden(\(!visible))")
        webView.evaluateJavaScript("window.__ydbSetBottomHidden && window.__ydbSetBottomHidden(\(!visible))")
    }

    func dismissWeChatTip() {
        tipDismissed = true
        showWeChatTip = false
    }

    /// 轮询查登录状态：电脑版扫码 iframe 出现就弹提示卡片；
    /// 万一进了手机版登录页，就弹手机版提示卡片。
    /// 每秒只做一次 URL 字符串判断，不再每秒往网页里桥三次：
    /// 扫码 iframe 只在登录页才查（进了表格就不用查了），
    /// 藏/恢复由网页里的 3 秒定时器自己补，导航完成和点
    /// “显示/隐藏”时 Swift 各调一次就够了。
    private func checkLoginState() {
        let urlString = webView.url?.absoluteString ?? ""
        if !showWeChatTip, !tipDismissed, urlString.contains("login") {
            webView.evaluateJavaScript("!!document.querySelector('iframe[src*=\"open.weixin.qq.com\"]')") { [weak self] result, _ in
                if result as? Bool == true {
                    self?.showWeChatTip = true
                }
            }
        }
        let mobileLogin = urlString.contains("login-mobile.html")
        if showMobileLoginTip != mobileLogin {
            showMobileLoginTip = mobileLogin
        }
    }

    /// 把屏幕上的微信登录二维码保存到相册。
    /// 网页截图 → Vision 找二维码 → 按位置裁出来 → 存相册。
    func saveWeChatQRCode() {
        qrSaveMessage = nil
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self else { return }
            guard let image, let cgImage = image.cgImage else {
                DispatchQueue.main.async { self.qrSaveMessage = "截图失败，再试一次" }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                guard let code = request.results?.first as? VNBarcodeObservation else {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                let width = CGFloat(cgImage.width)
                let height = CGFloat(cgImage.height)
                let box = code.boundingBox
                var rect = CGRect(
                    x: box.minX * width,
                    y: (1 - box.maxY) * height,
                    width: box.width * width,
                    height: box.height * height)
                let margin = max(rect.width, rect.height) * 0.08
                rect = rect.insetBy(dx: -margin, dy: -margin)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                guard let cropped = cgImage.cropping(to: rect) else {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                let qrImage = UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
                DispatchQueue.main.async {
                    UIImageWriteToSavedPhotosAlbum(
                        qrImage, self,
                        #selector(self.image(_:didFinishSavingWithError:contextInfo:)), nil)
                }
            }
        }
    }

    /// 重新生成登录二维码（只刷新登录框里的 iframe，页面和登录框不动）。
    func refreshWeChatQRCode() {
        qrSaveMessage = nil
        webView.evaluateJavaScript("""
            (function () {
              var f = document.querySelector('#account-auth-provider-iframe')
                || document.querySelector('iframe[src*="open.weixin.qq.com"]');
              if (!f) return false;
              f.src = f.src;
              return true;
            })()
            """) { [weak self] result, _ in
            if result as? Bool != true {
                DispatchQueue.main.async { self?.qrSaveMessage = "没找到二维码，点底栏刷新重新登录" }
            }
        }
    }

    @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        DispatchQueue.main.async {
            if error == nil {
                self.qrSaveMessage = "已保存到相册，去微信「扫一扫」→ 相册选它登录"
            } else {
                self.qrSaveMessage = "保存失败，请检查相册权限后重试"
            }
        }
    }
}

extension WebViewModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        checkLoginState()
        // 导航完成时各藏一次（一次性的，不进每秒轮询）。
        webView.evaluateJavaScript("window.__ydbApplyTopHidden && window.__ydbApplyTopHidden()")
        webView.evaluateJavaScript("window.__ydbApplyBottomHidden && window.__ydbApplyBottomHidden()")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if url.scheme == "weixin" {
            // 微信登录不要跳出 App：跳出去授权完会在微信里打开文档，回不来。
            // 拦下后扫码页还留在网页里，扫码或保存二维码都能继续登录。
            decisionHandler(.cancel)
            return
        }
        if url.host == "wxmpurl.cn" || url.host?.hasSuffix(".wxmpurl.cn") == true {
            // 微信小程序中转短链页，点进去就进了微信，回不来；拦下留在 App 里。
            decisionHandler(.cancel)
            return
        }
        if let scheme = url.scheme, ["mqq", "mqqapi"].contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        if navigationAction.targetFrame == nil {
            webView.load(URLRequest(url: url))
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if url.scheme == "weixin" { return nil }
        if url.host == "wxmpurl.cn" || url.host?.hasSuffix(".wxmpurl.cn") == true { return nil }
        if let scheme = url.scheme, ["mqq", "mqqapi"].contains(scheme) {
            UIApplication.shared.open(url)
            return nil
        }
        if url.scheme == "http" || url.scheme == "https" {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

struct DocWebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeUIView(context: Context) -> WKWebView { model.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// 常用字：反复要填的字（比如人名）。上面输入框里打字点“新建”
/// 加一个；点列表里一个就设成当前要粘的（打勾那个），双击表格
/// 格子就把这个粘进编辑框；左滑可以删。
struct SettingsView: View {
    @ObservedObject var model: WebViewModel
    @State private var newPhrase = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("顶部微调") {
                    Stepper(value: $model.mobileTopOffset, in: -80...0, step: 5) {
                        Text("手机版顶部：\(Int(model.mobileTopOffset))")
                    }
                    Stepper(value: $model.desktopTopOffset, in: -80...0, step: 5) {
                        Text("电脑版顶部：\(Int(model.desktopTopOffset))")
                    }
                    Text("负数是往上贴，每次调 5pt，调完马上生效，存在手机里。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section("常用字") {
                    HStack {
                        TextField("输入常用字，比如名字", text: $newPhrase)
                            .textFieldStyle(.roundedBorder)
                        Button("新建") {
                            model.addCommonPhrase(newPhrase)
                            newPhrase = ""
                        }
                        .disabled(newPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    ForEach(model.commonPhrases, id: \.self) { phrase in
                        HStack {
                            Text(phrase)
                            Spacer()
                            if phrase == model.currentPhrase {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            model.selectCommonPhrase(phrase)
                        }
                    }
                    .onDelete { model.deleteCommonPhrase(at: $0) }
                    Text("点一个设成要粘的，左滑可以删。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var model = WebViewModel()
    @State private var showDiagnose = false
    @State private var diagnoseText = ""

    /// 点底栏版本号，跑一次页面诊断（iframe 几个、“APP内打开”
    /// 在不在、顶栏行找没找到、底部按钮找到几个），弹出来看。
    private func runDiagnose() {
        model.webView.evaluateJavaScript("window.__ydbDiagnose && window.__ydbDiagnose()") { result, _ in
            if let s = result as? String, !s.isEmpty {
                diagnoseText = s
            } else {
                diagnoseText = "诊断没跑出来（页面还没加载完，或脚本没注入）"
            }
            showDiagnose = true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.barsVisible {
                titleBar
            }
            ZStack {
                DocWebView(model: model)
                    .ignoresSafeArea(edges: .bottom)
                    // 隐藏模式下网页顶栏往上贴：手机版和电脑版各用各的上移量。
                    // 键盘弹起正在编辑格子时放回 0，让顶上的确定/撤回能点着。
                    .padding(.top, model.barsVisible ? 0 : (model.isKeyboardVisible ? 0 : model.currentTopOffset))
                if model.showWeChatTip {
                    VStack {
                        weChatTipCard
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                        Spacer()
                    }
                } else if model.showMobileLoginTip {
                    VStack {
                        mobileLoginTipCard
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                        Spacer()
                    }
                }
                if !model.barsVisible {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button("显示") { model.setBarsVisible(true) }
                                .font(.subheadline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                                .shadow(radius: 3)
                                .padding(.trailing, 16)
                                .padding(.bottom, 28)
                        }
                    }
                }
                if model.isLoading {
                    ProgressView("正在打开文档…")
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                if let error = model.errorMessage {
                    VStack(spacing: 12) {
                        Text("文档没能打开")
                            .font(.headline)
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重新加载") { model.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 24)
                }
            }
            if model.barsVisible {
                bottomToolbar
            }
        }
        .alert("页面诊断", isPresented: $showDiagnose) {
            Button("好", role: .cancel) {}
        } message: {
            Text(diagnoseText)
        }
        .alert("粘贴没粘上", isPresented: Binding(
            get: { model.pasteDiagnose != nil },
            set: { if !$0 { model.pasteDiagnose = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.pasteDiagnose ?? "")
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
    }

    private var titleBar: some View {
        HStack {
            Spacer()
            Text("荣威预调表")
                .font(.headline)
            Spacer()
        }
        .frame(height: 44)
        .background(.ultraThinMaterial)
        .overlay(Divider(), alignment: .bottom)
    }

    private var bottomToolbar: some View {
        HStack {
            Button { model.webView.goBack() } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!model.canGoBack)
            Button { model.webView.goForward() } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!model.canGoForward)
            Spacer()
            Button { model.toggleUserAgent() } label: {
                Text(model.useDesktopUA ? "手机版" : "电脑版")
            }
            Button { model.reload() } label: {
                Image(systemName: "arrow.clockwise")
            }
            ShareLink(item: documentURL) {
                Image(systemName: "square.and.arrow.up")
            }
            Button("粘贴") { model.pasteCurrentPhrase() }
            Button("设置") { model.showSettings = true }
            Button("隐藏") { model.setBarsVisible(false) }
            Text(appVersion)
                .font(.caption2)
                .foregroundColor(.secondary)
                .onTapGesture { runDiagnose() }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(.ultraThinMaterial)
        .overlay(Divider(), alignment: .top)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private var weChatTipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("微信登录请扫码")
                    .font(.headline)
                Spacer()
                Button { model.dismissWeChatTip() } label: {
                    Image(systemName: "xmark")
                }
            }
            Text("微信登录只用扫码，不会跳到微信 App。用另一台手机的微信扫这个码，扫完直接在 App 里进文档。也可以保存二维码到相册，再到微信「扫一扫」→ 相册里选它；或点登录框里的“手机号”登录。登录后点右下角“显示”，再点底栏“手机版”切换回手机版编辑。")
                .font(.subheadline)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button("保存二维码到相册") { model.saveWeChatQRCode() }
                    .buttonStyle(.borderedProminent)
                Button("刷新二维码") { model.refreshWeChatQRCode() }
                    .buttonStyle(.bordered)
            }
            if let message = model.qrSaveMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 4)
    }

    private var mobileLoginTipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("手机版登录页没有二维码")
                .font(.headline)
            Text("这个页面是手机版登录，微信登录会跳到微信去。建议点“手机号”登录，或点底栏“电脑版”切换到电脑版扫码登录。")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 4)
    }
}
