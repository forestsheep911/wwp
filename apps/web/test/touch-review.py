"""Run with Vite on 5293. Screenshots use isolated fixture data, not a live account."""
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

phase = sys.argv[1] if len(sys.argv) > 1 else "after"
output = Path(".local-data/ui-touch-review")
output.mkdir(parents=True, exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    for width, height in [(360, 800), (390, 844), (768, 1024), (1024, 768), (1366, 1024), (1440, 900)]:
        page = browser.new_page(viewport={"width": width, "height": height}, has_touch=width < 1440, device_scale_factor=1)
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.goto("http://127.0.0.1:5293/test/fixtures/touch-review.html", wait_until="networkidle")
        page.locator(".movie-card").first.wait_for(state="attached")
        page.screenshot(path=str(output / f"{phase}-{width}.png"))
        assert not errors, errors
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), f"overflow at {width}"
        if phase == "after" and width < 1440:
            expand = page.get_by_role("button", name="展开片库筛选条件")
            assert expand.is_visible()
            expand.tap()
            filters = page.locator("[data-library-filter]")
            for button in filters.get_by_role("button").all():
                assert button.bounding_box()["height"] >= 44
            filters.get_by_role("button", name="剧情", exact=True).tap()
            expect(filters.get_by_role("button", name="剧情", exact=True)).to_have_attribute("aria-pressed", "true")
            filters.get_by_role("button", name="清除", exact=True).tap()
            page.get_by_role("button", name="收起片库筛选条件").tap()
            expect(page.get_by_role("button", name="更多功能")).to_have_count(0)
            account = page.get_by_role("button", name="账号 · 测试观众")
            account.tap()
            menu = page.get_by_role("menu")
            menu.wait_for()
            page.screenshot(path=str(output / f"{phase}-menu-{width}.png"))
            menu.get_by_role("menuitem", name="个人中心").tap()
            page.get_by_role("link", name="人物索引").tap()
            assert page.locator("[data-review-action]").inner_text() == "people"
            page.get_by_role("button", name="WWP 主菜单").tap()
            page.get_by_role("menuitem", name="分类").tap()
            if width < 768:
                card = page.locator(".movie-card").first
                card.get_by_role("button", name="想看", exact=True).tap()
                assert card.get_by_role("button", name="已想看", exact=True).get_attribute("aria-pressed") == "true"
                card.get_by_role("link", name="查看详情", exact=True).tap()
            else:
                page.locator("[data-gallery-card]").first.tap()
            page.locator("[data-detail-back]").wait_for(state="visible")
            page.screenshot(path=str(output / f"{phase}-detail-{width}.png"))
            page.locator("[data-detail-back]").tap()
            assert page.locator("[data-detail-back]").count() == 0
            account.tap()
            page.keyboard.press("Escape")
            expect(menu).not_to_be_visible()
            expect(account).to_be_focused()
            account.tap()
            menu.get_by_role("menuitem", name="站内信").tap()
            notice = page.get_by_role("dialog", name="测试站内信")
            expect(notice).to_be_visible()
            expect(notice.get_by_role("button", name="关闭")).to_be_focused()
            notice.get_by_role("button", name="关闭").tap()
            expect(notice).not_to_be_visible()
            account.tap()
            menu.get_by_role("menuitem", name="个人中心").tap()
            page.get_by_role("button", name="切换浅色外观").tap()
            expect(page.locator("html")).to_have_attribute("data-theme", "light")
            page.screenshot(path=str(output / f"{phase}-light-{width}.png"), animations="disabled")
            search_label = "搜索影片" if width < 1024 else "搜索片名、导演或演员"
            page.get_by_role("button", name=search_label).tap()
            assert page.locator("[data-review-action]").inner_text() == "搜索已打开"
        print(json.dumps({"phase": phase, "width": width, "passed": True}))
        page.close()
    browser.close()
