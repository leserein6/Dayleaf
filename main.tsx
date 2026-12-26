import React, { useState, useEffect } from "react";
import { createRoot } from "react-dom/client";
import "./style.css";
type Task = {
  ID: number;
  Version?: number;
  Title: string;
  Date: string;
  Time: string;
  Status: number;
  Category: number;
};
const paths = {
  cal: "M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M7 3v4m10-4v4M3 10h18M8 15l3 3 5-5",
  board: "M3 4h18v16H3zM9 4v16m6-16v16",
  sun: "M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1",
  plus: "M5 12h14M12 5v14",
  l: "M15 6l-6 6 6 6",
  r: "M9 6l6 6-6 6",
  ok: "M5 12l5 5L19 7",
  menu: "M3 6h18M3 12h18M3 18h18",
  x: "M6 6l12 12M6 18L18 6",
  clock: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2",
};
const icon = (k: keyof typeof paths) => (
    <svg viewBox="0 0 24 24">
      <path d={paths[k]} />
    </svg>
  ),
  pad = (n: number) => String(n).padStart(2, "0");
const cats = ["工作", "学习", "生活", "运动"],
  states = ["待开始", "进行中", "已完成"],
  days = "一二三四五六日";
const color = (i: number) => {
  const [c, b, t] = [
    "548ae6 e8f1ff 3066b5",
    "976bdc f1eafd 784cb4",
    "eba044 fff1da a96415",
    "42ae88 def6eb 247a60",
  ][i].split(" ");
  return {
    "--c": "#" + c,
    "--bg": "#" + b,
    "--ink": "#" + t,
  } as React.CSSProperties;
};
const day = (s: string) => new Date(s + "T12:00:00"),
  key = (d: Date) =>
    [d.getFullYear(), pad(d.getMonth() + 1), pad(d.getDate())].join("-"),
  today = () => key(new Date()),
  idx = (s: string) => (day(s).getDay() + 6) % 7;
function move(s: string, n: number, month = false) {
  let d = day(s);
  if (month) {
    let a = d.getDate();
    d.setDate(1);
    d.setMonth(d.getMonth() + n);
    d.setDate(
      Math.min(a, new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()),
    );
  } else d.setDate(d.getDate() + n);
  return key(d);
}
async function api(
  path = "tasks",
  body?: unknown,
  method = body === undefined ? "GET" : "POST",
) {
  const r = await fetch("/api/" + path, {
    method,
    headers: {
      "X-Dayleaf": "1",
      "X-Account": String(activeID),
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!r.ok) {
    if (r.status === 401 && activeID)
      window.dispatchEvent(new Event("expired"));
    const msgs: Record<number, string> = {
      400: "请检查输入。密码需 10–72 字节，用户名需 3–32 位字母、数字或下划线。",
      401: "账号或密码错误，或登录已过期。",
      403: "邀请码无效或访问地址与服务配置不符。",
      409:
        path === "register"
          ? "用户名已存在。"
          : path === "import"
            ? "该账号已导入过旧版数据。"
            : "任务已变化，请关闭编辑框并刷新后重试。",
      429: "操作太频繁，请稍后再试。",
      502: "解析失败，请检查 DeepSeek 配置。",
    };
    throw Error(msgs[r.status] || "服务暂不可用，请检查网络与数据库。");
  }
  return r.status === 204 ? null : r.json();
}
type Account = { ID: number; Name: string };
let activeID = 0;
function Session() {
  const [user, setUser] = useState<Account | null | undefined>(),
    [register, mode] = useState(false),
    [error, report] = useState(""),
    [busy, setBusy] = useState(false);
  function login(account: Account | null) {
    activeID = account?.ID ?? 0;
    setUser(account);
  }
  useEffect(() => {
    document.body.classList.toggle("dark", localStorage.theme === "dark");
    const expire = () => login(null);
    window.addEventListener("expired", expire);
    api("me")
      .then(login)
      .catch(() => login(null));
    return () => window.removeEventListener("expired", expire);
  }, []);
  if (user) return <App key={user.ID} user={user} logout={() => login(null)} />;
  if (user === undefined) return <div className="auth">正在读取账号…</div>;
  return (
    <div className="auth">
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          const values = Object.fromEntries(new FormData(e.currentTarget));
          setBusy(true);
          report("");
          try {
            login(await api(register ? "register" : "login", values));
          } catch (e) {
            report((e as Error).message);
          } finally {
            setBusy(false);
          }
        }}
      >
        <div className="brand">
          <b>{icon("cal")}</b>Dayleaf
        </div>
        <h2>{register ? "创建账号" : "登录日序"}</h2>
        <p className="muted">
          {register
            ? "使用启动时生成的邀请码注册。"
            : "登录后查看你的日历、待办和任务看板。"}
        </p>
        <label>
          用户名
          <input
            autoComplete="username"
            name="Username"
            required
            pattern="[a-zA-Z0-9_]{3,32}"
            placeholder="3–32 位字母、数字或下划线"
          />
        </label>
        <label>
          密码
          <input
            name="Password"
            type="password"
            autoComplete={register ? "new-password" : "current-password"}
            minLength={10}
            maxLength={72}
            required
            placeholder="至少 10 个字符"
          />
        </label>
        {register && (
          <label>
            邀请码
            <input
              name="Invite"
              required
              autoComplete="off"
              placeholder="见首次启动终端"
            />
          </label>
        )}
        {error && (
          <p role="alert" className="error">
            {error}
          </p>
        )}
        <button className="add" disabled={busy}>
          {busy ? "请稍候…" : register ? "注册并登录" : "登录"}
        </button>
        <button
          type="button"
          className="muted"
          disabled={busy}
          onClick={() => {
            mode(!register);
            report("");
          }}
        >
          {register ? "已有账号？登录" : "首次使用？创建账号"}
        </button>
      </form>
    </div>
  );
}

function App({ user, logout }: { user: Account; logout: () => void }) {
  const [sel, select] = useState(today),
    [mini, setMini] = useState(today),
    [view, setView] = useState(0),
    [tasks, setTasks] = useState<Task[]>([]),
    [draft, edit] = useState<Task | null>(null),
    [filters, filter] = useState([0, 1, 2, 3]),
    [menu, show] = useState(false),
    [dark, theme] = useState(localStorage.theme === "dark"),
    [err, error] = useState(""),
    [ai, enable] = useState(false),
    [busy, wait] = useState(false),
    [prompt, ask] = useState<string | null>(null);
  function go(d: string, v = view) {
    select(d);
    setMini(d);
    setView(v);
    show(false);
  }
  function add(Date = sel, Time = "") {
    edit({
      ID: 0,
      Title: "",
      Date,
      Time,
      Category: filters[0] ?? 0,
      Status: 0,
    });
  }
  async function load() {
    const r = await api();
    setTasks(r.tasks);
    enable(r.ai);
  }
  useEffect(() => {
    const sync = () => {
      if (!document.hidden)
        load().catch(() => error("无法同步日程，请检查网络。"));
    };
    sync();
    const timer = setInterval(sync, 15000);
    window.addEventListener("focus", sync);
    return () => {
      clearInterval(timer);
      window.removeEventListener("focus", sync);
    };
  }, []);
  useEffect(() => {
    document.body.classList.toggle("dark", dark);
    localStorage.theme = dark ? "dark" : "light";
  }, [dark]);
  async function run(f: () => Promise<void>) {
    if (busy) return;
    wait(true);
    error("");
    try {
      await f();
    } catch (e) {
      error(e instanceof Error ? e.message : "操作失败");
    } finally {
      wait(false);
    }
  }
  function save(t: Task, remove = false) {
    run(async () => {
      if (remove)
        await api(
          "tasks/" + t.ID + "?version=" + t.Version,
          undefined,
          "DELETE",
        );
      else await api("tasks", t);
      edit(null);
      if (!remove) {
        go(t.Date);
        if (!filters.includes(t.Category)) filter([...filters, t.Category]);
      }
      await load();
    });
  }
  const all = tasks.filter((t) => filters.includes(t.Category)),
    list = all.filter((t) => t.Date === sel),
    done = list.filter((t) => t.Status === 2);
  const month = (s: string) =>
      day(s).getFullYear() + "年" + (day(s).getMonth() + 1) + "月",
    md = (s: string) => day(s).getMonth() + 1 + "月" + day(s).getDate() + "日";
  const drag = (t: Task) => ({
    draggable: true,
    onDragStart: (e: React.DragEvent) =>
      e.dataTransfer.setData("text/plain", String(t.ID)),
  });
  const drop = (patch: Partial<Task>) => ({
    onDragOver: (e: React.DragEvent) => e.preventDefault(),
    onDrop: (e: React.DragEvent) => {
      e.preventDefault();
      const t = tasks.find(
        (t) => t.ID === Number(e.dataTransfer.getData("text/plain")),
      );
      if (t) save({ ...t, ...patch });
    },
  });
  function chip(t: Task) {
    return (
      <button
        key={t.ID}
        style={color(t.Category)}
        title={t.Title}
        {...drag(t)}
        className={"chip " + (t.Status === 2 ? "done" : "")}
        onClick={(e) => {
          e.stopPropagation();
          edit(t);
        }}
      >
        <i className="dot" />
        {view ? t.Time + " " : ""}
        {t.Title}
      </button>
    );
  }
  function row(t: Task) {
    return (
      <div className="task" key={t.ID} style={color(t.Category)} {...drag(t)}>
        <button
          aria-label="切换完成"
          className={"check " + (t.Status === 2 ? "checked" : "")}
          onClick={() => save({ ...t, Status: t.Status === 2 ? 0 : 2 })}
        >
          {t.Status === 2 && icon("ok")}
        </button>
        <button onClick={() => edit(t)}>
          <span className={t.Status === 2 ? "done" : ""}>{t.Title}</span>
          <div className="meta">
            <i className="dot" />
            {cats[t.Category]}　{view === 3 ? md(t.Date) : ""} {t.Time}
          </div>
        </button>
      </div>
    );
  }
  function nav(sm = false) {
    return [-1, 1].map((n) => (
      <button
        key={n}
        aria-label={n < 0 ? "上一页" : "下一页"}
        onClick={() =>
          sm
            ? setMini(move(mini, n, true))
            : go(move(sel, n * (view === 1 ? 7 : 1), !view))
        }
      >
        {icon(n < 0 ? "l" : "r")}
      </button>
    ));
  }
  function grid(sm = false) {
    const m = sm ? mini : sel,
      f = m.slice(0, 8) + "01",
      week = !sm && view === 1,
      start = week ? move(sel, -idx(sel)) : move(f, -idx(f)),
      n = week
        ? 1
        : Math.ceil((idx(f) + day(move(move(f, 1, true), -1)).getDate()) / 7);
    return (
      <div
        className={sm ? "mini" : "grid " + (week ? "week" : "month")}
        style={{ "--n": n } as React.CSSProperties}
      >
        {[...days].map((x) =>
          sm ? (
            <small key={x}>{x}</small>
          ) : (
            <div key={x} className="weekday">
              周{x}
            </div>
          ),
        )}
        {Array.from({ length: n * 7 }, (_, i) => {
          const d = move(start, i),
            outside = d.slice(0, 7) !== m.slice(0, 7),
            cl = d === today() ? "now" : outside && !week ? "dim" : "",
            num = day(d).getDate(),
            a = all.filter((t) => t.Date === d);
          return sm ? (
            <button
              key={d}
              className={cl + (d === sel ? " selected" : "")}
              onClick={() => go(d, view === 3 ? 0 : view)}
            >
              {num}
            </button>
          ) : (
            <div
              key={d}
              {...drop({ Date: d })}
              className={
                "cell " +
                (sel === d ? "focus" : outside && !week ? "outside" : "")
              }
              onClick={() => go(d)}
              onDoubleClick={() => add(d)}
            >
              <div className={"num " + cl}>{num}</div>
              {a.slice(0, week ? undefined : 2).map(chip)}
              {!week && a.length > 2 && <small>+{a.length - 2}</small>}
            </div>
          );
        })}
      </div>
    );
  }
  const cancel = () => {
    ask(null);
    edit(null);
    error("");
  };

  return (
    <>
      <aside className={menu ? "open" : ""}>
        <div className="brand">
          <b>{icon("cal")}</b>Dayleaf
          <button className="mobile" onClick={() => show(false)}>
            {icon("x")}
          </button>
        </div>
        <small style={{ overflowWrap: "anywhere", marginLeft: 10 }}>
          {user.Name}
        </small>
        <button className={view < 2 ? "on" : ""} onClick={() => go(sel, 0)}>
          {icon("cal")}日历
        </button>
        <button
          className={view === 2 ? "on" : ""}
          onClick={() => go(today(), 2)}
        >
          {icon("sun")}今天
        </button>
        <button className={view === 3 ? "on" : ""} onClick={() => go(sel, 3)}>
          {icon("board")}任务看板
        </button>
        <div className="sep" />
        <div className="row between">
          <strong>{month(mini)}</strong>
          <div>{nav(true)}</div>
        </div>
        {grid(true)}
        <div className="sep" />
        <div className="row between muted">
          我的分类<button onClick={() => filter([0, 1, 2, 3])}>全部</button>
        </div>
        {cats.map((c, i) => (
          <button
            key={c}
            style={color(i)}
            onClick={() =>
              filter(
                filters.includes(i)
                  ? filters.filter((x) => x !== i)
                  : [...filters, i],
              )
            }
          >
            <i className="dot" />
            {c}
            <span style={{ marginLeft: "auto" }}>
              {filters.includes(i) && icon("ok")}
            </span>
          </button>
        ))}
        <div style={{ flex: 1 }} />
        <button
          onClick={() => {
            ask("");
            show(false);
          }}
        >
          {icon("clock")}DeepSeek 录入
        </button>
        <input
          type="file"
          hidden
          id="legacy"
          accept=".json"
          onChange={(e) => {
            const f = e.currentTarget.files?.[0];
            e.currentTarget.value = "";
            if (!f) return;
            show(false);
            run(async () => {
              if (f.size > 8 * 1024 * 1024) throw Error("文件超过 8 MB");
              const rows = JSON.parse(await f.text());
              if (!Array.isArray(rows) || !rows.length || rows.length > 10000)
                throw Error("请使用旧版导出的 JSON，包含 1 至 10000 项。");
              if (
                confirm(
                  "向账号 " +
                    user.Name +
                    " 追加 " +
                    rows.length +
                    " 条任务？每个账号只能导入一次。",
                )
              ) {
                await api("import", rows);
                await load();
                alert("已导入 " + rows.length + " 条任务。");
              }
            });
          }}
        />
        <button onClick={() => document.getElementById("legacy")?.click()}>
          {icon("cal")}导入旧版日程
        </button>
        <button onClick={() => theme(!dark)}>
          {icon("sun")}
          {dark ? "浅" : "深"}色模式
        </button>
        <button
          className="muted"
          onClick={() =>
            run(async () => {
              await api("logout", {});
              logout();
            })
          }
        >
          {icon("x")}退出登录
        </button>
      </aside>
      <main>
        <header>
          <button className="mobile" onClick={() => show(true)}>
            {icon("menu")}
          </button>
          <h2>{view === 3 ? "任务看板" : view === 2 ? md(sel) : month(sel)}</h2>
          {view !== 3 && (
            <>
              {nav()}
              <button className="outline" onClick={() => go(today())}>
                今天
              </button>
            </>
          )}
          <div className="tabs">
            {["月", "周", "日"].map((v, i) => (
              <button
                key={v}
                className={view === i ? "active" : ""}
                onClick={() => go(sel, i)}
              >
                {v}
              </button>
            ))}
          </div>
          <button className="add" onClick={() => add()}>
            {icon("plus")}
            <span>新建任务</span>
          </button>
        </header>
        {err && <div className="error">{err}</div>}
        {view < 2 ? (
          grid()
        ) : view === 3 ? (
          <div className="board">
            {states.map((s, i) => (
              <div key={s} className="col" {...drop({ Status: i })}>
                <strong>{s}</strong>
                {all.filter((t) => t.Status === i).map(row)}
              </div>
            ))}
          </div>
        ) : (
          Array.from({ length: 25 }, (_, i) => {
            const time = i ? pad(i - 1) + ":00" : "";
            return (
              <div
                key={i}
                className="slot"
                {...drop({ Time: time })}
                onClick={() => add(sel, time)}
              >
                <small>{time || "全天"}</small>
                <div>
                  {list
                    .filter((t) => t.Time.slice(0, 2) === time.slice(0, 2))
                    .map(chip)}
                </div>
              </div>
            );
          })
        )}
      </main>
      <section>
        <div className="row between">
          <h3>{sel === today() ? "今日" : "当日"}待办</h3>
          <button onClick={() => add()}>{icon("plus")}</button>
        </div>
        <div className="muted">
          {md(sel)} · 星期{days[idx(sel)]}
        </div>
        <div className="row between muted" style={{ marginTop: 24 }}>
          完成进度
          <strong>
            {done.length} / {list.length}
          </strong>
        </div>
        <div className="progress">
          <div
            style={{ width: (100 * done.length) / (list.length || 1) + "%" }}
          />
        </div>
        <strong>
          待完成　<small>{list.length - done.length}</small>
        </strong>
        {list.filter((t) => t.Status !== 2).map(row)}
        <div>
          <button className="quick" onClick={() => add()}>
            {icon("plus")}添加待办
          </button>
        </div>
        {done.length > 0 && (
          <details open>
            <summary className="muted">已完成　{done.length}</summary>
            {done.map(row)}
          </details>
        )}
      </section>
      {(draft || prompt !== null) && (
        <dialog
          ref={(d) => {
            if (d && !d.open) d.showModal();
          }}
          onCancel={(e) => {
            e.preventDefault();
            if (!busy) cancel();
          }}
        >
          <div className="row between">
            <h3>
              {draft ? (draft.ID ? "编辑任务" : "新建任务") : "DeepSeek 录入"}
            </h3>
            <button disabled={busy} onClick={cancel}>
              {icon("x")}
            </button>
          </div>
          {err && <p className="error">{err}</p>}
          {draft ? (
            <form
              onSubmit={(e) => {
                e.preventDefault();
                save(draft);
              }}
            >
              <label>
                任务名称
                <input
                  autoFocus
                  required
                  maxLength={150}
                  value={draft.Title}
                  onChange={(e) => edit({ ...draft, Title: e.target.value })}
                />
              </label>
              <div className="row">
                <label>
                  日期
                  <input
                    required
                    type="date"
                    value={draft.Date}
                    onChange={(e) => edit({ ...draft, Date: e.target.value })}
                  />
                </label>
                <label>
                  时间（可选）
                  <input
                    type="time"
                    value={draft.Time}
                    onChange={(e) => edit({ ...draft, Time: e.target.value })}
                  />
                </label>
              </div>
              <div className="row">
                {(["Category", "Status"] as const).map((k, i) => (
                  <label key={k}>
                    {i ? "状态" : "分类"}
                    <select
                      value={draft[k]}
                      onChange={(e) =>
                        edit({ ...draft, [k]: Number(e.target.value) })
                      }
                    >
                      {(i ? states : cats).map((s, j) => (
                        <option key={s} value={j}>
                          {s}
                        </option>
                      ))}
                    </select>
                  </label>
                ))}
              </div>
              <div className="row between">
                <div>
                  {draft.ID > 0 && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        confirm("删除此任务？") && save(draft, true)
                      }
                    >
                      删除
                    </button>
                  )}
                </div>
                <button disabled={busy || !draft.Title.trim()} className="add">
                  保存任务
                </button>
              </div>
            </form>
          ) : ai ? (
            <>
              <p className="help">
                仅将下方文字和今天的日期发给
                DeepSeek。解析后可编辑，确认后保存。
              </p>
              <textarea
                placeholder="明天晚上七点读 Go 源码"
                maxLength={500}
                value={prompt ?? ""}
                onChange={(e) => ask(e.target.value)}
              />
              <button
                className="add"
                disabled={busy || !prompt?.trim()}
                onClick={() =>
                  run(async () => {
                    edit(await api("parse", prompt));
                    ask(null);
                  })
                }
              >
                {busy ? "正在解析…" : "解析为草稿"}
              </button>
            </>
          ) : (
            <p className="help">
              请在服务器的 .env 中配置 DEEPSEEK_API_KEY，然后重新运行 sh
              start.sh。
            </p>
          )}
        </dialog>
      )}
    </>
  );
}
createRoot(document.getElementById("app")!).render(<Session />);
