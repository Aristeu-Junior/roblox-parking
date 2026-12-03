-- Niveis: 80 fases do jogo de estacionar (estilo Dr. Parking 4)
-- Convenção: ang = giro (CFrame.Angles(0,ang,0)); frente = (-sen(ang), -cos(ang)) em (x,z); direita = (cos(ang), -sen(ang)).
-- Regras de progressão (resumo do jogo original): fases 1-14 = 1 vaga; 15-29 = 2; 30-40 = 3; 41-78 = 2; 79-80 = 3.
-- Todas as fases são determinísticas (semente = número da fase) e validadas por M.validar.
local M = {}
local SW, SL = 8.6, 15.2 -- largura e comprimento de uma vaga (studs)
M.SW, M.SL = SW, SL
local PI = math.pi
local CAR_HW, CAR_HL = 3.15, 5.9 -- meio-tamanho do carro do jogador (igual ao script do jogo)

-- ===== geometria (mesma convenção do jogo) =====
local function cantos(r)
	local c, s = math.cos(r.th), math.sin(r.th)
	local out = {}
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			out[#out + 1] = { r.x + c * r.hw * sx - s * r.hl * sz, r.z - s * r.hw * sx - c * r.hl * sz }
		end
	end
	return out
end
local function proj(pts, ax, az)
	local mn, mx = math.huge, -math.huge
	for _, p in ipairs(pts) do
		local d = p[1] * ax + p[2] * az
		if d < mn then mn = d end
		if d > mx then mx = d end
	end
	return mn, mx
end
local function retRet(a, b)
	local ca, cb = cantos(a), cantos(b)
	for _, th in ipairs({ a.th, b.th }) do
		for _, ax in ipairs({ { math.cos(th), -math.sin(th) }, { -math.sin(th), -math.cos(th) } }) do
			local a1, a2 = proj(ca, ax[1], ax[2])
			local b1, b2 = proj(cb, ax[1], ax[2])
			if a2 < b1 or b2 < a1 then return false end
		end
	end
	return true
end
local function retCirc(a, c)
	local dx, dz = c.x - a.x, c.z - a.z
	local lx = dx * math.cos(a.th) - dz * math.sin(a.th)
	local lz = -dx * math.sin(a.th) - dz * math.cos(a.th)
	local qx, qz = math.clamp(lx, -a.hw, a.hw), math.clamp(lz, -a.hl, a.hl)
	local ex, ez = lx - qx, lz - qz
	return ex * ex + ez * ez < c.r * c.r
end

-- forma de colisão de cada obstáculo: {circ=true,x,z,r} ou {x,z,hw,hl,th}
function M.forma(o)
	local t, a = o.t, o.ang or 0
	if t == "cone" then return { circ = true, x = o.x, z = o.z, r = 1.3 }
	elseif t == "caixa" then return { x = o.x, z = o.z, hw = 2, hl = 2, th = a }
	elseif t == "barreira" then return { x = o.x, z = o.z, hw = 5, hl = 0.7, th = a }
	elseif t == "cerca" then return { x = o.x, z = o.z, hw = 5, hl = 0.5, th = a }
	elseif t == "grama" then return { circ = true, x = o.x, z = o.z, r = o.r }
	elseif t == "placa" then return { x = o.x, z = o.z, hw = 2.6, hl = 0.5, th = a }
	elseif t == "parede" then return { x = o.x, z = o.z, hw = (o.w or 12) / 2, hl = 1.2, th = a }
	end
end

-- teste genérico forma x forma, com folga m
local function choca(f, g, m)
	m = m or 0
	if f.circ and g.circ then
		local dx, dz = f.x - g.x, f.z - g.z
		local r = f.r + g.r + m
		return dx * dx + dz * dz < r * r
	elseif f.circ then
		return retCirc({ x = g.x, z = g.z, hw = g.hw + m, hl = g.hl + m, th = g.th }, { x = f.x, z = f.z, r = f.r })
	elseif g.circ then
		return retCirc({ x = f.x, z = f.z, hw = f.hw + m, hl = f.hl + m, th = f.th }, { x = g.x, z = g.z, r = g.r })
	end
	return retRet({ x = f.x, z = f.z, hw = f.hw + m, hl = f.hl + m, th = f.th }, g)
end

-- ===== construtores de fileiras de vagas =====
local function fila(n, cx, cz, ang, passo)
	local out = {}
	local ca, sa = math.cos(ang), math.sin(ang)
	for i = 1, n do
		local off = (i - (n + 1) / 2) * passo
		out[#out + 1] = { x = cx + off * ca, z = cz - off * sa, ang = ang }
	end
	return out
end
local function junta(...)
	local out = {}
	for _, l in ipairs({ ... }) do
		for _, v in ipairs(l) do out[#out + 1] = v end
	end
	return out
end
local function rectVaga(v, ext) -- vaga + corredor de manobra à frente/atrás
	return { x = v.x, z = v.z, hw = SW / 2 + 1, hl = SL / 2 + (ext or 0), th = v.ang }
end

-- ===== arquétipos de mapa =====
-- cada um devolve {hx,hz,inicio,vagas,obst}
local A = {}
function A.reta(p)
	local hx, hz = p.hx or 62, p.hz or 56
	return { hx = hx, hz = hz, inicio = { x = p.sx or 0, z = hz - 18, ang = 0 }, vagas = fila(p.nv, 0, -(hz - 22), 0, p.passo), obst = {} }
end
function A.re(p) -- vagas ATRÁS do carro: obriga a dar ré
	local hx, hz = p.hx or 62, p.hz or 56
	return { hx = hx, hz = hz, inicio = { x = p.sx or 0, z = -8, ang = 0 }, vagas = fila(p.nv, 0, hz - 20, 0, p.passo),
		obst = { { t = "caixa", x = -hx + 20, z = 10, ang = 0.3 }, { t = "caixa", x = hx - 20, z = -14, ang = 0 } } }
end
function A.lateral(p)
	local hx, hz = p.hx or 62, p.hz or 56
	local lado = p.esq and -1 or 1
	return { hx = hx, hz = hz, inicio = { x = -lado * 36, z = 30, ang = 0 },
		vagas = fila(p.nv, lado * (hx - 12), 0, -lado * PI / 2, p.passo),
		obst = { { t = "cone", x = 0, z = -20 }, { t = "cone", x = 0, z = 20 } } }
end
function A.opostas(p)
	local hx, hz = p.hx or 62, p.hz or 58
	return { hx = hx, hz = hz, inicio = { x = 0, z = 0, ang = 0 },
		vagas = junta(fila(p.nv, 0, -(hz - 18), 0, p.passo), fila(p.nv, 0, hz - 18, PI, p.passo)),
		obst = { { t = "barreira", x = -30, z = 0, ang = 0 }, { t = "barreira", x = 30, z = 0, ang = 0 } } }
end
function A.ilha(p)
	local hx, hz = p.hx or 66, p.hz or 60
	return { hx = hx, hz = hz, inicio = { x = 0, z = hz - 16, ang = 0 }, vagas = fila(p.nv, 0, -(hz - 16), 0, p.passo),
		obst = { { t = "grama", x = 0, z = 0, r = p.ilhaR or 14 }, { t = "cerca", x = -40, z = -10, ang = 0 }, { t = "cerca", x = 40, z = -10, ang = 0 } } }
end
function A.slalom(p)
	local hx, hz = p.hx or 62, p.hz or 60
	local ob = {}
	local zs = { 22, 8, -6, -20 }
	for i, z in ipairs(zs) do ob[#ob + 1] = { t = "grama", x = (i % 2 == 1) and -22 or 22, z = z, r = 5 } end
	return { hx = hx, hz = hz, inicio = { x = 0, z = hz - 14, ang = 0 }, vagas = fila(p.nv, 0, -(hz - 18), 0, p.passo), obst = ob }
end
function A.slalomCorredor(p) -- fase 13: corredor com 8 canteiros alternando de lado
	local hx, hz = 26, 78
	local ob = {}
	for i = 1, 8 do ob[#ob + 1] = { t = "grama", x = (i % 2 == 1) and -9 or 9, z = 56 - (i - 1) * 10, r = 4 } end
	return { hx = hx, hz = hz, inicio = { x = 0, z = hz - 12, ang = 0 }, vagas = fila(3, 0, -(hz - 20), 0, p.passo), obst = ob }
end
function A.corredor(p)
	local hx, hz = p.hx or 26, p.hz or 74
	return { hx = hx, hz = hz, inicio = { x = 0, z = 60, ang = 0 }, vagas = fila(math.min(p.nv, 4), -17, -10, PI / 2, p.passo),
		obst = { { t = "cone", x = 8, z = 36 }, { t = "cone", x = -8, z = 20 }, { t = "barreira", x = 10, z = -6, ang = PI / 2 } } }
end
function A.corredorEstreito(p) -- fase 29: arena longa e estreita
	local hx, hz = 22, 76
	return { hx = hx, hz = hz, inicio = { x = 0, z = hz - 12, ang = 0 }, vagas = fila(math.min(p.nv, 4), 0, -(hz - 20), 0, p.passo),
		obst = { { t = "cone", x = -9, z = 24 }, { t = "cone", x = 9, z = 4 }, { t = "cone", x = -9, z = -14 } } }
end
function A.canto(p)
	local hx, hz = p.hx or 66, p.hz or 58
	return { hx = hx, hz = hz, inicio = { x = hx - 26, z = hz - 18, ang = p.angIni or 0 }, vagas = fila(p.nv, 0, -(hz - 20), 0, p.passo),
		obst = { { t = "cerca", x = -30, z = 8, ang = 0 }, { t = "cone", x = 18, z = -4 }, { t = "cone", x = -6, z = 14 } } }
end
function A.tres(p)
	local hx, hz = p.hx or 68, p.hz or 62
	return { hx = hx, hz = hz, inicio = { x = 0, z = 0, ang = 0 },
		vagas = junta(fila(p.nv, 0, -(hz - 20), 0, p.passo), fila(p.nv, 0, hz - 20, PI, p.passo), fila(3, -(hx - 12), 0, PI / 2, p.passo)),
		obst = { { t = "barreira", x = 32, z = -14, ang = 0 }, { t = "cone", x = 34, z = 4 }, { t = "caixa", x = 30, z = 24, ang = 0 } } }
end
function A.pequena(p) -- arenas pequenas (fases 47 e 48 do jogo original)
	local hx, hz = 34, 40
	return { hx = hx, hz = hz, inicio = { x = 0, z = hz - 12, ang = 0 }, vagas = fila(3, 0, -(hz - 10), 0, p.passo), obst = {} }
end
function A.cheia(p) -- fases mais cheias (64 e 70)
	local hx, hz = p.hx or 80, p.hz or 64
	return { hx = hx, hz = hz, inicio = { x = -(hx - 16), z = 0, ang = 0 },
		vagas = junta(fila(p.nv, 0, -(hz - 18), 0, p.passo), fila(p.nv, 0, hz - 18, PI, p.passo)),
		obst = { { t = "grama", x = 0, z = 0, r = 6 }, { t = "barreira", x = -40, z = 12, ang = 0 }, { t = "barreira", x = 40, z = -12, ang = 0 } } }
end

-- ===== plano de cada fase =====
-- [n] = { arquétipo, nº de vagas, parâmetros extras }
local PLANO = {
	[1] = { "reta", 5 }, [2] = { "reta", 5, { sx = 26 } }, [3] = { "re", 5 }, [4] = { "re", 5 }, [5] = { "re", 5 },
	[6] = { "lateral", 5 }, [7] = { "ilha", 5, { ilhaR = 12 } }, [8] = { "lateral", 5, { esq = true } }, [9] = { "reta", 5 },
	[10] = { "opostas", 5 }, [11] = { "canto", 5 }, [12] = { "slalom", 5 }, [13] = { "slalomCorredor", 3 }, [14] = { "reta", 6 },
	[29] = { "corredorEstreito", 4 }, [30] = { "canto", 5, { angIni = math.rad(315) } },
	[44] = { "canto", 5, { angIni = math.rad(45) } }, [47] = { "pequena", 3 }, [48] = { "pequena", 3 },
	[49] = { "ilha", 6, { ilhaR = 14 } }, [61] = { "ilha", 6, { ilhaR = 16 } }, [63] = { "ilha", 6, { ilhaR = 14 } },
	[21] = { "ilha", 6, { ilhaR = 12 } },
	[64] = { "cheia", 9 }, [70] = { "cheia", 5 },
}
local CICLO = { "reta", "opostas", "lateral", "canto", "tres", "slalom", "re", "corredor", "ilha", "lateral" }

local function nMissoes(n)
	if n <= 14 then return 1 elseif n <= 29 then return 2 elseif n <= 40 then return 3 elseif n <= 78 then return 2 end
	return 3
end

-- obstáculos extras (sorteados com semente), longe das vagas e do início
local function espalhar(F, n, rng)
	local qtd = math.clamp(math.floor((n - 3) / 8), 0, 8)
	if n >= 64 and n ~= 64 and n ~= 70 then qtd = math.min(qtd + 1, 9) end
	qtd = math.min(qtd, math.floor(F.hx * F.hz / 450)) -- arenas pequenas não ficam entupidas
	if qtd == 0 then return end
	local proib = {}
	for _, v in ipairs(F.vagas) do proib[#proib + 1] = rectVaga(v, 16) end
	local ang0 = F.inicio.ang
	proib[#proib + 1] = { x = F.inicio.x - math.sin(ang0) * 6, z = F.inicio.z - math.cos(ang0) * 6, hw = 9, hl = 26, th = ang0 }
	local fixos = {}
	for _, o in ipairs(F.obst) do fixos[#fixos + 1] = M.forma(o) end
	local tipos = { "cone", "cone", "caixa", "barreira", "cerca", "placa", "parede", "grama" }
	local tentativas = 0
	local colocados = 0
	while colocados < qtd and tentativas < 400 do
		tentativas += 1
		local t = tipos[rng:NextInteger(1, #tipos)]
		if n < 8 and (t == "grama" or t == "parede") then t = "cone" end
		local o = { t = t, x = rng:NextNumber(-F.hx + 12, F.hx - 12), z = rng:NextNumber(-F.hz + 12, F.hz - 12), ang = (rng:NextInteger(0, 3)) * PI / 2 + ((rng:NextInteger(0, 1) == 1) and 0.35 or 0) }
		if t == "grama" then o.r = rng:NextNumber(3.5, 6) end
		if t == "parede" then o.w = rng:NextNumber(8, 14) end
		local f = M.forma(o)
		local ok = true
		for _, r in ipairs(proib) do if choca(f, r, 1) then ok = false break end end
		if ok then for _, g in ipairs(fixos) do if choca(f, g, 11) then ok = false break end end end
		if ok then
			F.obst[#F.obst + 1] = o; fixos[#fixos + 1] = f; colocados += 1
		end
	end
end

local function escolherMissoes(F, n, rng)
	local m = math.min(nMissoes(n), #F.vagas)
	local lista, usados = {}, {}
	local tent = 0
	while #lista < m and tent < 100 do
		tent += 1
		local i = rng:NextInteger(1, #F.vagas)
		if not usados[i] then usados[i] = true; lista[#lista + 1] = i end
	end
	return lista
end

local function gerar(n)
	local rng = Random.new(n * 7919 + 17)
	local plano = PLANO[n]
	local arq, nv, extra
	if plano then arq, nv, extra = plano[1], plano[2], plano[3] or {}
	else
		arq = CICLO[(n - 15) % #CICLO + 1]
		nv = math.clamp(3 + math.floor(n / 14), 3, 7)
		extra = { esq = (n % 2 == 0) }
		if arq == "ilha" then extra.ilhaR = 10 + (n % 6) end
		if arq == "corredor" or arq == "slalom" then nv = math.min(nv, 5) end
	end
	local passo = 11.6 - 1.8 * (n / 80)
	if arq == "cheia" then passo = 9.8 end
	local p = { nv = nv, passo = passo }
	for k, v in pairs(extra) do p[k] = v end
	local F = A[arq](p)
	F.nome = "Fase " .. n
	F.arq = arq
	espalhar(F, n, rng)
	F.missoes = escolherMissoes(F, n, rng)
	return F
end

M.fases = {}
for n = 1, 80 do M.fases[n] = gerar(n) end

-- ===== validação: devolve lista de problemas (vazia = ok) =====
function M.validar(F, n)
	local prob = {}
	local function add(s) prob[#prob + 1] = ("fase %d (%s): %s"):format(n, F.arq or "?", s) end
	if #F.missoes < 1 then add("sem missões") end
	for _, m in ipairs(F.missoes) do if not F.vagas[m] then add("missão aponta vaga inexistente " .. tostring(m)) end end
	for i, v in ipairs(F.vagas) do
		for _, c in ipairs(cantos({ x = v.x, z = v.z, hw = SW / 2, hl = SL / 2, th = v.ang })) do
			if math.abs(c[1]) > F.hx or math.abs(c[2]) > F.hz then add("vaga " .. i .. " fora da arena") break end
		end
	end
	local carro = { x = F.inicio.x, z = F.inicio.z, hw = CAR_HW, hl = CAR_HL, th = F.inicio.ang }
	for _, c in ipairs(cantos(carro)) do
		if math.abs(c[1]) > F.hx - 1 or math.abs(c[2]) > F.hz - 1 then add("início fora da arena") break end
	end
	for i, o in ipairs(F.obst) do
		local f = M.forma(o)
		if not f then add("obstáculo de tipo desconhecido: " .. tostring(o.t))
		else
			if choca(f, carro, 0.5) then add("obstáculo " .. i .. " (" .. o.t .. ") em cima do carro inicial") end
			if math.abs(f.x) > F.hx - 3 or math.abs(f.z) > F.hz - 3 then add("obstáculo " .. i .. " perto demais do muro") end
			for j, v in ipairs(F.vagas) do
				if choca(f, rectVaga(v, 0), 0) then add("obstáculo " .. i .. " (" .. o.t .. ") dentro da vaga " .. j) end
			end
		end
	end
	for i, v in ipairs(F.vagas) do
		if retRet(carro, { x = v.x, z = v.z, hw = 3.7, hl = 6.4, th = v.ang }) then add("carro inicial em cima da vaga " .. i) end
		for j = i + 1, #F.vagas do
			local w = F.vagas[j]
			if retRet({ x = v.x, z = v.z, hw = SW / 2 - 0.3, hl = SL / 2 - 0.3, th = v.ang }, { x = w.x, z = w.z, hw = SW / 2 - 0.3, hl = SL / 2 - 0.3, th = w.ang }) then
				add("vagas " .. i .. " e " .. j .. " se sobrepõem")
			end
		end
	end
	return prob
end

return M
