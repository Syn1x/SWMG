local T=...
local A,R,eq,check=T.A,T.A.MageRequests,T.eq,T.check
local function withChat(run)
    T.reset()
    local windows=A.db.windows;A.db.windows={}
    local g={class="MAGE",faction="Alliance",invites={},timers={},group={},secret={},units={},known={},leaves=0}
    local create=CreateFrame
    local mocks={
        UnitClass=function() return g.class,g.class end,
        UnitFactionGroup=function() return g.faction end,
        UnitName=function(unit)
            if unit=="player" then return "Caster","Home Realm" end
            local member=g.units[unit];if member then return member.name,member.realm end
        end,
        UnitGUID=function(unit)
            if unit=="player" then return "Player-Self" end
            local member=g.units[unit];return member and member.guid
        end,
        IsInRaid=function() return g.raidSize~=nil end,
        LE_PARTY_CATEGORY_HOME=1,
        IsInGroup=function(category)
            eq(category,1)
            if g.grouped~=nil then return g.grouped end
            return next(g.units)~=nil
        end,
        StaticPopupDialogs={PARTY_INVITE={timeout=60}},
        GetNumGroupMembers=function() return g.raidSize or 0 end,
        GetRaidRosterInfo=function(i)
            local member=g.units["raid"..i]
            return nil,nil,nil,nil,nil,nil,member and member.rosterZone
        end,
        UnitIsConnected=function(unit) return g.units[unit].connected end,
        C_Map={GetBestMapForUnit=function(unit)
            g.mapReads=(g.mapReads or 0)+1
            return g.units[unit].mapID
        end,GetMapInfo=function(id)
            return ({[1]={name="Ironforge"},[2]={name="Stormwind City"},[3]={name=g.secret}})[id]
        end},
        InCombatLockdown=function() return g.combat or false end,
        RegisterStateDriver=function(frame,state,driver) frame.driver={state,driver} end,
        C_SpellBook={IsSpellKnown=function(id) return g.known[id] or false end},
        CreateFrame=function(kind,name,parent,template)
            local frame=create(kind,name,parent,template)
            if kind=="CheckButton" then
                parent.checkCount=(parent.checkCount or 0)+1
                frame.SetChecked=function(self,value) self.checked=value end
            end
            if template and template:find("Secure",1,true) then
                assert(not g.combat);frame.attributes={}
                frame.SetAttribute=function(self,k,v) assert(not g.combat);self.attributes[k]=v end
            end
            return frame
        end,
        UnitInParty=function(name) return g.group[name] end,
        UnitInRaid=function() end,
        C_PartyInfo={InviteUnit=function(name) table.insert(g.invites,name);return g.inviteResult end,
            LeaveParty=function() g.leaves=g.leaves+1 end},
        C_Timer={After=function(seconds,fn) table.insert(g.timers,{fn=fn,seconds=seconds}) end},
        issecretvalue=function(v) return v==g.secret end,
    }
    local old,original={},{}
    local fields={"events","enabled","current","recent","pending","panel","partyPanel"}
    for _,k in ipairs(fields) do old[k]=R[k];R[k]=nil end
    for k,v in pairs(mocks) do original[k]=_G[k];_G[k]=v end
    function g.chat(message,sender,event,guid)
        R.events:GetScript("OnEvent")(R.events,event or "CHAT_MSG_CHANNEL",message,sender or "Alia",
            nil,nil,nil,nil,nil,nil,nil,nil,1,guid or "Player-Customer")
    end
    function g.click(which) R.panel[which]:GetScript("OnClick")() end
    function g.event(event,...) R.events:GetScript("OnEvent")(R.events,event,...) end
    local ok,err=xpcall(function() run(g) end,debug.traceback)
    if R.events then R.events:UnregisterAllEvents() end
    if R.panel then R.panel:Hide() end
    if R.partyPanel then R.partyPanel:Hide() end
    for _,k in ipairs(fields) do R[k]=old[k] end
    for k in pairs(mocks) do _G[k]=original[k] end
    A.db.windows=windows
    assert(ok,err)
end

T.test("Keep popup after invite waits for the invited player, arms the requested portal and leaves only on click",function()
    withChat(function(g)
        R:Configure();local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        check(not A.ViewChoice("mageKeepInvite",false));f.mageKeepInvite:GetScript("OnClick")()
        check(A.ViewChoice("mageKeepInvite",false));g.known[11419]=true
        g.chat("LF port to Darn from SW","Alia-OtherRealm");T.advance(18);g.timers[1].fn()
        eq(R.panel.age:GetText(),"18s ago");check(R.panel:IsShown());g.click("invite")
        local req=R.current;check(req.invited and not req.joined);eq(req.destination,"Darnassus")
        eq(R.panel.invite:GetText(),"Invited");eq(R.panel.decline:GetText(),"Dismiss");check(R.panel:IsShown())
        g.click("invite");eq(#g.invites,1)
        T.advance(19);g.timers[2].fn();eq(R.current,req)
        g.units.party1={name="Alia",realm="Home Realm",guid="Player-Unrelated"};g.event("GROUP_ROSTER_UPDATE")
        check(not R.partyPanel);eq(g.leaves,0)
        g.units.party2={name="Alia",realm="OtherRealm",guid="Player-Customer"};g.event("GROUP_ROSTER_UPDATE")
        local panel=R.partyPanel;check(req.joined);check(panel:IsShown());check(not R.panel:IsShown())
        eq(panel.portal.template,"SecureActionButtonTemplate");eq(panel.portal.attributes.type1,"spell")
        eq(panel.portal.attributes.spell1,11419);eq(panel.portal:GetText(),"Create portal: Darnassus")
        check(panel.portal.enabled);eq(panel.portal:GetScript("OnClick"),nil);eq(g.leaves,0)
        panel.portal:GetScript("PreClick")(panel.portal);eq(panel.portal.attributes.type1,"spell")
        g.chat("LF mage water","Dee",nil,"Player-Dee");panel.leave:GetScript("OnClick")();eq(g.leaves,1)
        g.units.party2=nil;g.units.party1=nil;panel.leave:GetScript("OnClick")();eq(g.leaves,1)
        panel.portal:GetScript("PreClick")(panel.portal);eq(panel.portal.attributes.type1,nil)
        g.event("GROUP_ROSTER_UPDATE");check(not panel:IsShown());eq(R.current.sender,"Dee")
        eq(R.panel.invite:GetText(),"Invite");check(R.panel.invite.enabled);eq(#g.invites,1)
    end)
end)

T.test("unanswered Mage requests expire in 20 seconds even when Keep request open is toggled",function()
    withChat(function(g)
        R:Configure()
        g.chat("LF mage water","Ada");T.advance(15);R:SetKeepInvite(true)
        g.chat("LF port to IF","Pia");T.advance(4);g.timers[1].fn();eq(R.current.sender,"Ada")
        T.advance(1);g.timers[2].fn();eq(R.current.sender,"Pia");eq(R.panel.age:GetText(),"5s ago")
        T.advance(15);g.click("invite");check(not R.current);eq(#g.invites,0);check(not R.panel:IsShown())
    end)
end)

T.test("manual and automatic invites wait for the client's invite window",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true)
        g.chat("LF portal to SW","Pia");T.advance(19.5);g.click("invite")
        T.advance(59.5);g.timers[1].fn();eq(R.current.sender,"Pia");T.near(g.timers[2].seconds,.5)
        T.advance(.5);g.timers[2].fn();check(not R.current);check(not R.panel:IsShown())
        A.SaveViewChoice("mageAutoWater",true);g.chat("WTB mage water","Ada")
        check(R.current.invited);eq(#g.invites,2);T.advance(20);g.timers[3].fn();eq(R.current.sender,"Ada")
        T.advance(40);g.timers[4].fn()
        check(not R.current);check(not R.panel:IsShown());eq(g.leaves,0)
    end)
end)

T.test("a customer in the roster at timeout keeps the group controls until they leave",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true)
        g.chat("LF port to SW","Pia");g.click("invite")
        g.units.party1={name="Pia",guid="Player-Customer",mapID=1}
        T.advance(60);g.timers[1].fn();check(R.current.joined);check(R.partyPanel:IsShown())
        T.advance(300);g.timers[2].fn();check(R.partyPanel:IsShown());eq(R.partyPanel.sender:GetText(),"Pia || Ironforge")
        g.units.party1=nil;T.advance(5);g.timers[3].fn();check(not R.current);check(not R.partyPanel:IsShown())
        eq(g.leaves,0)
    end)
end)

T.test("the group panel survives a late join, roster gaps and a customer's departure while the party remains",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true);g.known[10059]=true
        g.chat("LF portal to SW","Pia");g.click("invite")
        T.advance(25);g.timers[1].fn();check(R.current.invited)
        local pia={name="Pia",guid="Player-Customer",mapID=1}
        g.units.party1=pia;g.grouped=true;g.event("GROUP_ROSTER_UPDATE")
        local panel=R.partyPanel;eq(panel.portal.attributes.spell1,10059)
        g.units.party1={guid=g.secret};g.event("GROUP_ROSTER_UPDATE");check(panel:IsShown());check(not panel.portal.enabled)
        g.units.party1=pia;g.event("GROUP_ROSTER_UPDATE");check(panel.portal.enabled)
        g.units.party1={name="Other",guid="Player-Other"};T.advance(300);g.timers[2].fn()
        check(panel:IsShown());check(not panel.portal.enabled);eq(panel.portal.attributes.type1,nil)
        g.event("GROUP_LEFT",2);check(panel:IsShown());eq(g.leaves,0)
        panel.leave:GetScript("OnClick")();eq(g.leaves,1)
        g.event("GROUP_LEFT",1);check(not R.current);check(not panel:IsShown())
    end)
end)

T.test("Mage auto-invite controls persist independently and distinguish water from food",function()
    withChat(function(g)
        R:Configure();local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        check(not f.mageAutoWater.checked and not f.mageAutoPortal.checked)
        g.chat("WTB mage water","Ada");eq(#g.invites,0)
        check(not R.panel.checkCount);f.mageAutoWater:GetScript("OnClick")()
        eq(#g.invites,1);eq(g.invites[1],"Ada");check(not R.current)
        check(A.ViewChoice("mageAutoWater",false));check(not A.ViewChoice("mageAutoPortal",false))
        g.chat("LF water","Ada","CHAT_MSG_WHISPER");eq(#g.invites,1)
        g.chat("Can you conjure food please?","Baker","CHAT_MSG_WHISPER");eq(R.current.kind,"Food");g.click("decline")
        g.chat("LF port to IF","Pia");eq(#g.invites,1);eq(R.current.kind,"Portal")
        f.mageAutoPortal:GetScript("OnClick")();eq(g.invites[2],"Pia");check(not R.current)
        g.chat("WTB mage water","Will");g.chat("LF portal to Darn","Pat")
        eq(g.invites[3],"Will");eq(g.invites[4],"Pat")
        f.mageAutoWater:GetScript("OnClick")()
        g.chat("LF mage water","Uma");eq(R.current.sender,"Uma");eq(#g.invites,4)
        g.chat("LF port to SW","Lee");eq(g.invites[5],"Lee");eq(R.current.sender,"Uma")
        local reopened={panels={Settings=T.widget()}};A.BuildSettingsUI(reopened)
        check(not reopened.mageAutoWater.checked and reopened.mageAutoPortal.checked)
        eq(reopened.panels.Settings.checkCount,2)
    end)
end)

T.test("kept Mage popup shows the matched customer's zone on join and follows delayed or changing map data",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true)
        g.chat("LF portal from Stormwind to Darn","Alia");g.click("invite")
        eq(R.panel.sender:GetText(),"Alia");eq(g.mapReads,nil)
        g.units.party1={name="Alia",guid="Player-Unrelated",mapID=2}
        local customer={name="Alia",guid="Player-Customer",mapID=1}
        g.units.party2=customer;g.event("GROUP_ROSTER_UPDATE")
        local panel=R.partyPanel
        eq(panel.sender:GetText(),"Alia || Ironforge");eq(panel.portal:GetText(),"Create portal: Darnassus")
        customer.mapID=nil;g.event("GROUP_ROSTER_UPDATE")
        eq(panel.sender:GetText(),"Alia || Location unavailable")
        local function tick(seconds) T.advance(seconds);g.timers[#g.timers].fn() end
        customer.mapID=2;tick(1);eq(panel.sender:GetText(),"Alia || Stormwind City")
        customer.mapID=1;tick(5);eq(panel.sender:GetText(),"Alia || Ironforge")
        customer.connected=false;tick(5);eq(panel.sender:GetText(),"Alia || Offline")
        customer.connected=true;customer.mapID=g.secret;tick(5);eq(panel.sender:GetText(),"Alia || Location unavailable")
        customer.mapID=3;tick(1);eq(panel.sender:GetText(),"Alia || Location unavailable")
        g.units.party1=customer;g.units.party2={name="Bryn",guid="Player-Bryn",mapID=2}
        customer.mapID=1;tick(1);eq(panel.sender:GetText(),"Alia || Ironforge")
        panel.dismiss:GetScript("OnClick")();local reads=g.mapReads;tick(10);eq(g.mapReads,reads)
    end)
end)

T.test("a joined water customer uses their own raid roster zone when no map is available",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true);A.SaveViewChoice("mageAutoWater",true)
        g.chat("LF mage water","Dee");check(R.current.invited)
        g.raidSize=2;g.units.raid1={guid="Player-Other",rosterZone="Ironforge"}
        g.units.raid2={guid="Player-Customer",rosterZone="Darnassus"};g.event("GROUP_ROSTER_UPDATE")
        eq(R.partyPanel.sender:GetText(),"Dee || Darnassus");check(not R.partyPanel.portal:IsShown())
    end)
end)

T.test("Settings place scans first and keep Mage request preferences together in the right column",function()
    withChat(function(g)
        for _,class in ipairs({"MAGE","WARRIOR"}) do
            g.class=class
            local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
            eq(f.scanMode.point[3],f.brokerHistory.point[3])
            for _,control in pairs(f.optionButtons) do
                check(f.scanMode.point[3]-25>control.point[3])
            end
            if class=="MAGE" then
                check(f.optionButtons.glow.point[3]-25>f.mageKeepInvite.point[3])
                check(f.mageKeepInvite.point[3]-25>f.mageRequests.point[3])
                eq(f.mageRequests.point[3],f.magePortalOrigin.point[3]);eq(f.mageRequests.point[3],f.magePreview.point[3])
                check(f.mageRequests.point[3]-25>f.mageAutoWater.point[3])
                eq(f.mageAutoWater.point[2],f.mageRequests.point[2]);eq(f.mageAutoWater.point[3],f.mageAutoPortal.point[3])
                check(f.mageAutoWater.point[2]+164<=f.mageAutoPortal.point[2])
            else
                check(not f.mageAutoWater and not f.mageAutoPortal)
                check(f.optionButtons.glow.point[3]-25>f.saleChatWindow.point[3])
            end
        end
    end)
end)

T.test("auto-invites apply chat and city filters before sending and keep previews simulated",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind");R:ShowPreview()
        local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        check(not R.panel.checkCount);f.mageAutoPortal:GetScript("OnClick")();g.click("invite");g.click("dismiss")
        eq(#g.invites,0);check(not R.current)
        g.chat("LF port from IF to SW","WrongCity");g.chat("WTS portals in SW","Seller")
        g.chat("LF port from SW to Dalaran","WrongDestination");g.chat("LF port to IF","Caster",nil,"Player-Self")
        g.group.Member=true;g.chat("LF port to IF","Member");eq(#g.invites,0)
        g.chat("LF portal to IF from SW","Ali-OtherRealm");eq(g.invites[1],"Ali-OtherRealm")
        g.chat("LF portal to IF from SW","Ali-OtherRealm","CHAT_MSG_WHISPER");eq(#g.invites,1)
        A.SaveViewChoice("mageRequests",false);R:Configure();g.chat("LF portal from SW to Darn","Kit")
        eq(#g.invites,1);check(not R.current)
    end)
end)

T.test("automatic invites retain their own customer and recover from a refused invite",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true);A.SaveViewChoice("mageAutoPortal",true)
        g.inviteResult=false;g.chat("LF portal to SW","Elle",nil,"Player-Elle")
        local panel=R.panel;check(panel.invite.enabled);eq(panel.invite:GetText(),"Invite");check(not R.current.invited)
        g.inviteResult=nil;g.click("invite");check(R.current.invited);eq(panel.invite:GetText(),"Invited")
        g.chat("LF portal to IF","Em",nil,"Player-Em");eq(#g.invites,3);eq(g.invites[3],"Em");eq(R.current.sender,"Elle")
        g.chat("LF portal to IF","Em",nil,"Player-Em");eq(#g.invites,3)
        g.units.party1={name="Em",guid="Player-Em"};g.group.Em=true;g.event("GROUP_ROSTER_UPDATE")
        check(not R.partyPanel);g.click("decline");check(R.current.joined);eq(R.current.sender,"Em")
        eq(R.partyPanel.portal:GetText(),"Create portal: Ironforge");eq(#g.invites,3)
    end)
end)

T.test("kept requests handle unknown spells, ambiguous destinations, refreshments and dismissal without leaving",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true)
        for i,spec in ipairs({{"WTB port IF to SW","Stormwind",10059},{"Can someone port me?",nil},
            {"WTB port to SW or Darn",nil},{"Can someone port if you can?",nil},{"LF mage water",nil}}) do
            local sender="Customer"..i;local guid="Player-"..i
            g.chat(spec[1],sender,nil,guid);g.click("invite");eq(R.current.destination,spec[2])
            g.units.party1={name=sender,guid=guid};g.event("GROUP_ROSTER_UPDATE")
            local panel=R.partyPanel;check(panel:IsShown());eq(panel.portal.attributes.spell1,nil);check(not panel.portal.enabled)
            eq(panel.portal:IsShown(),R.current.kind=="Portal")
            if spec[3] then
                g.known[spec[3]]=true;g.event("SPELLS_CHANGED");eq(panel.portal.attributes.spell1,spec[3])
            end
            panel.dismiss:GetScript("OnClick")();check(not R.current);check(not panel:IsShown())
            g.units.party1=nil
        end
        eq(g.leaves,0)
    end)
end)

T.test("combat defers portal controls and disabling a retained invite cannot arm a stale spell",function()
    withChat(function(g)
        R:Configure();R:SetKeepInvite(true);g.known[11416]=true
        g.chat("LF portal to IF","Alia");g.click("invite")
        g.combat=true;g.units.party1={name="Alia",guid="Player-Customer"};g.event("GROUP_ROSTER_UPDATE")
        check(R.current.joined);check(not R.partyPanel)
        g.combat=false;g.event("PLAYER_REGEN_ENABLED")
        local panel=R.partyPanel;check(panel:IsShown());eq(panel.portal.attributes.spell1,11416)
        eq(panel.driver[2],"[combat] hide; idle")
        g.combat=true;panel:Hide();R:SetKeepInvite(false);check(not R.current)
        g.combat=false;g.event("PLAYER_REGEN_ENABLED");check(not panel:IsShown());eq(g.leaves,0)
        R:SetKeepInvite(true);g.inviteResult=false;g.chat("LF portal to IF","Bryn",nil,"Player-Bryn");g.click("invite")
        check(not R.current);check(not R.panel:IsShown())
    end)
end)

T.test("Mage requests show the original sender and message, and only Invite calls the party API",function()
    withChat(function(g)
        R:Configure();local text="Looking for level 55 mage water, can tip 2g!"
        g.chat(text,"Alia-OtherRealm","CHAT_MSG_CHANNEL")
        eq(R.panel.sender:GetText(),"Alia-OtherRealm");eq(R.panel.message:GetText(),text);eq(R.current.kind,"Water")
        g.chat(text,"Alia-OtherRealm","CHAT_MSG_YELL")
        g.chat("Looking for port from Stormwind to Darn","Bryn-HomeRealm","CHAT_MSG_SAY")
        eq(R.current.sender,"Alia-OtherRealm");eq(#R.pending,1);eq(#g.invites,0)
        g.click("decline");eq(R.current.kind,"Portal");eq(R.current.sender,"Bryn-HomeRealm");eq(#g.invites,0)
        g.timers[1].fn();eq(R.current.sender,"Bryn-HomeRealm")
        g.click("invite");g.click("invite");eq(#g.invites,1);eq(g.invites[1],"Bryn-HomeRealm")
        check(not R.panel:IsShown());eq(#A.FeatureState().ledger,0)
        g.chat(text,"Alia-OtherRealm","CHAT_MSG_WHISPER");check(not R.current)
    end)
end)

T.test("Mage requests filter advertisements, own and grouped senders, unrelated goods and restricted chat",function()
    withChat(function(g)
        R:Configure()
        for _,message in ipairs({"WTS mage water and ports, PST","Selling mage water if you need any",
            "Does anyone need a portal?", "LF1M mage for Dark Portal", "WTB Essence of Water",
            "WTB [Rune of Portals]", "looking for water walking potions", "need a mage for Stocks",
            "that port was great", "wtb |Hitem:portal|h[Heavy Leather]|h"}) do
            g.chat(message);check(not R.current,message)
        end
        g.chat("WTB portal","Caster-HomeRealm","CHAT_MSG_CHANNEL","Player-Self")
        g.chat("WTB portal","Caster","CHAT_MSG_SAY","")
        g.chat("WTB portal","Alia","CHAT_MSG_WHISPER_INFORM")
        g.chat(g.secret);g.chat("WTB portal",g.secret);g.chat("WTB portal","Alia","CHAT_MSG_SAY",g.secret)
        g.group.Alia=true;g.chat("WTB portal");check(not R.current)
        g.chat("WTB |cffffffff|Hitem:8079|h[Conjured Crystal Water]|h|r","Caster-OtherRealm","CHAT_MSG_GUILD")
        eq(R.current.sender,"Caster-OtherRealm");eq(R.panel.message:GetText(),"WTB [Conjured Crystal Water]")
        g.group["Caster-OtherRealm"]=true;g.click("invite");eq(#g.invites,0)
    end)
end)

T.test("water price chatter is ignored and a later purchase request from the same sender still works",function()
    withChat(function(g)
        R:Configure();A.SaveViewChoice("mageAutoWater",true)
        for _,message in ipairs({
            "tipping for mage water is way cheaper than buying from an innkeeper",
            "Buying mage water is cheaper than buying it from the vendor",
            "Buying water from a mage is cheaper than the inn",
            "Can anyone explain why mage water is so expensive?",
            "What level does a mage need to learn to conjure water?",
            "Can you believe how much mage water costs?", "I don't need mage water anymore",
            "Do I need mage water for this?", "Does anyone need water? I have extra",
            "I saw someone selling mage water in SW", "Please stop buying mage water",
            "WTS mage water", "WTB Essence of Water",
        }) do
            for _,channel in ipairs({"CHAT_MSG_CHANNEL","CHAT_MSG_WHISPER"}) do
                g.chat(message,"Ada",channel);check(not R.current,message);eq(#g.invites,0,message)
            end
        end
        eq(#R.recent,0);eq(#R.pending,0)
        g.chat("WTB mage water, the innkeeper is too expensive","Ada");eq(g.invites[1],"Ada")
    end)
end)

T.test("water buyers can use trade shorthand, polite questions, quantities, links and tips",function()
    withChat(function(g)
        R:Configure()
        for i,message in ipairs({
            "LF water in SW", "Need water from a mage in IF", "Looking for level 55 mage water, can tip 2g!",
            "Can I get two stacks of lvl 55 mage water?", "Anyone have any spare water?",
            "Any mages selling water in Stormwind?", "can anyone spare some mage water please?",
            "Could you conjure me some water?", "LF mage to make water", "water pls",
            "LF mage for water", "any mage for water?", "hi could you give me some water?",
            "Tipping for mage water in SW", "WTB |cffffffff|Hitem:8079|h[Conjured Crystal Water]|h|r",
            "Buying mage water is cheaper than the inn. I need some mage water please!",
        }) do
            g.chat(message,"Buyer"..i);check(R.current,message);eq(R.current.kind,"Water");g.click("decline")
        end
        g.chat("mage water?","Whisperer","CHAT_MSG_WHISPER");check(R.current);eq(R.current.kind,"Water")
    end)
end)

T.test("Mage request settings stop chat prompts immediately and expired requests cannot invite",function()
    withChat(function(g)
        g.class="WARRIOR";R:Configure();check(not R.events)
        local f={panels={Settings=T.widget()}}
        A.BuildSettingsUI(f);check(not f.mageRequests);check(not f.magePreview)
        g.class="MAGE";R:Configure();A.BuildSettingsUI(f);check(f.mageRequests)
        g.chat("can you conjure food please?","Alia","CHAT_MSG_WHISPER")
        eq(R.current.kind,"Food")
        f.mageRequests:GetScript("OnClick")()
        check(not A.ViewChoice("mageRequests",true));check(not R.current);check(not R.panel:IsShown())
        g.chat("WTB portal");check(not R.current)
        R:Configure();check(not R.enabled)
        f.mageRequests:GetScript("OnClick")();check(R.enabled)
        g.chat("portal to Darn?","Alia","CHAT_MSG_WHISPER")
        g.chat("LF mage water","Bryn");eq(#R.pending,1)
        T.advance(121);g.click("invite")
        eq(#g.invites,0);check(not R.current);check(not R.panel:IsShown())
        g.chat("looking for port to SW","Bryn");eq(R.current.sender,"Bryn")
        T.advance(120);g.timers[#g.timers].fn();check(not R.current);check(not R.panel:IsShown())
    end)
end)

T.test("Mage settings preview works with alerts off and shares its saved position with live requests",function()
    withChat(function(g)
        A.SaveViewChoice("mageRequests",false);R:Configure()
        local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        local test=f.magePreview:GetScript("OnClick")
        test();local panel=R.panel
        check(panel:IsShown());eq(T.plain(panel.title:GetText()),"Mage request preview  ·  Portal")
        eq(panel.decline:GetText(),"Close");check(panel.invite.enabled);check(not panel.dismiss:IsShown())
        test();R:SetOrigin("Ironforge");eq(R.panel,panel);eq(#R.pending,0);eq(#R.recent,0);eq(#g.timers,1)
        g.combat=true;g.click("invite");check(panel:IsShown());eq(#g.invites,0)
        eq(panel.invite:GetText(),"Leave group");eq(panel.decline:GetText(),"Create portal: Darnassus")
        eq(panel.sender:GetText(),"Example player || Stormwind City");eq(g.mapReads,nil)
        check(panel.dismiss:IsShown());check(not R.partyPanel);check(not panel.decline.template)
        g.click("decline");check(panel:IsShown());eq(panel.headingSuffix,"  ·  Portal previewed")
        g.combat=false
        local w,h=A.WindowScreen()
        panel.GetCenter=function()return w*.25,h*.75 end
        panel:GetScript("OnDragStart")(panel);panel:GetScript("OnDragStop")(panel)
        g.click("invite");check(not panel:IsShown());eq(g.leaves,0)
        check(not R.enabled);check(not A.ViewChoice("mageRequests",true))
        f.mageRequests:GetScript("OnClick")()
        g.chat("LF port from IF to SW","Bryn")
        eq(R.panel,panel);eq(panel.point[4],w*.25);eq(panel.point[5],h*.75)
        eq(panel.sender:GetText(),"Bryn");eq(panel.decline:GetText(),"Decline");check(panel.invite.enabled)
        eq(panel.invite:GetText(),"Invite");check(not panel.dismiss:IsShown())
    end)
end)

T.test("testing a Mage popup preserves live requests and their original expiration",function()
    withChat(function(g)
        R:Configure();local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        local test=f.magePreview:GetScript("OnClick")
        test();local sample=R.current
        g.chat("LF mage water","Alia");eq(R.current,sample)
        T.advance(15);g.chat("WTB port to IF","Bryn");T.advance(5)
        g.timers[1].fn();eq(R.current.sender,"Bryn");eq(R.panel.age:GetText(),"5s ago")
        local live=R.current
        test();eq(R.current,live);eq(#g.timers,2);eq(#g.invites,0)
        g.click("invite");eq(#g.invites,1);eq(g.invites[1],"Bryn")
    end)
end)

T.test("a Mage prompt expiring during a click cannot invite the next sender",function()
    withChat(function(g)
        R:Configure();g.chat("LF mage water","Alia")
        T.advance(15);g.chat("WTB portal to SW","Bryn")
        R.panel.invite:GetScript("OnMouseDown")()
        T.advance(5);g.timers[1].fn()
        eq(R.current.sender,"Bryn");g.click("invite")
        eq(#g.invites,0);eq(R.current.sender,"Bryn")
        R.panel.invite:GetScript("OnMouseDown")();g.click("invite")
        eq(#g.invites,1);eq(g.invites[1],"Bryn")
    end)
end)

T.test("Mage message age ticks while RGB is off and queued requests expire at their own 20-second deadline",function()
    withChat(function(g)
        A.options.glow=false;R:Configure()
        g.chat("LF mage water","Alia")
        eq(R.panel.age:GetText(),"Just now");eq(g.timers[1].seconds,1)
        T.advance(1);g.timers[1].fn();eq(R.panel.age:GetText(),"1s ago")
        T.advance(5.25);g.chat("WTB portal to SW","Bryn")
        T.advance(13.75);g.timers[2].fn()
        eq(R.current.sender,"Bryn");eq(R.panel.age:GetText(),"13s ago");T.near(g.timers[3].seconds,.25)
        T.advance(5.25);g.timers[3].fn();eq(R.panel.age:GetText(),"19s ago")
        T.advance(1);g.timers[4].fn();check(not R.current);check(not R.panel:IsShown())
        eq(#g.invites,0);g.chat("LF mage water","Alia");eq(R.current.sender,"Alia")
    end)
end)

T.test("a dismissed Mage preview timer cannot close a reopened preview",function()
    withChat(function(g)
        R:Configure();check(R:ShowPreview());T.advance(10);g.click("decline");check(R:ShowPreview())
        T.advance(10);g.timers[1].fn();check(R.panel:IsShown());eq(#g.timers,2)
        g.timers[2].fn();eq(R.panel.age:GetText(),"10s ago")
        T.advance(10);g.timers[3].fn();check(not R.panel:IsShown());eq(#g.invites,0)
    end)
end)

T.test("the simulated group gets time to view both buttons and hands off to waiting requests",function()
    withChat(function(g)
        R:Configure();R:ShowPreview();T.advance(18);g.click("invite")
        T.advance(300);g.timers[1].fn();check(R.current.previewJoined);check(R.panel:IsShown())
        g.chat("LF mage water","Alia");T.advance(18);g.timers[2].fn()
        eq(R.current.sender,"Alia");check(not R.panel.dismiss:IsShown());g.click("decline")
        R:ShowPreview();g.click("invite");g.click("dismiss")
        check(not R.current);eq(g.leaves,0);eq(#g.invites,0)
    end)
end)

T.test("Ports from filters departure in either order and updates pending prompts through Settings",function()
    withChat(function(g)
        R:Configure()
        local f={panels={Settings=T.widget()}};A.BuildSettingsUI(f)
        local function selectCity(city)
            f.magePortalOrigin:GetScript("OnClick")();T.choose(city)
            eq(A.ViewChoice("magePortalOrigin","Any city"),city)
        end
        g.chat("LF port to Darn from IF","Alia")
        g.chat("WTB port from SW to Darn","Bryn")
        g.chat("LF mage water","Cy")
        selectCity("Stormwind")
        eq(R.current.sender,"Bryn");eq(#R.pending,1)
        g.click("decline");eq(R.current.kind,"Water");g.click("decline")
        for _,text in ipairs({"LF port to Darn from IF","LF port from Ironforge to Stormwind",
            "WTB port IF -> SW","Need portal TB to SW","LF port from Booty Bay to Stormwind"}) do
            g.chat(text,"Alia");check(not R.current,text)
        end
        g.chat("LF port to Darn from SW","Alia");eq(R.current.origin,"Stormwind");g.click("decline")
        g.chat("WTB portal Stormwind -> IF","Dee");eq(R.current.origin,"Stormwind");g.click("decline")
        g.chat("In SW, looking for portal to IF if possible","Ena");eq(R.current.origin,"Stormwind");g.click("decline")
        g.chat("LF port to Darn, I'm in SW","Hugh");eq(R.current.origin,"Stormwind");g.click("decline")
        g.faction="Horde";selectCity("Thunder Bluff");g.chat("Need a port Thunder Bluff to Org","Fay")
        eq(R.current.origin,"Thunder Bluff");g.click("decline")
        g.faction="Alliance";selectCity("Any city");g.chat("LF port to Darn","Gia");eq(R.current.sender,"Gia")
        eq(#g.invites,0)
    end)
end)

T.test("Mage prompt restores its dragged position and has a separate four-sided RGB outline",function()
    withChat(function(g)
        A.options.glow=true;R:Configure();g.chat("LF mage water")
        local panel,glow=R.panel,R.panel.promptGlow
        eq(panel.point[1],"TOP");check(glow:IsShown());check(glow~=A.sectionGlow)
        check(glow.closed and glow.count<=100)
        T.near(glow.segments[1].core.thickness,1.65)
        eq(glow.segments[1].soft.thickness,3);eq(glow.segments[1].halo.thickness,6)
        local last=glow.segments[glow.count].core
        check(last.startPoint[3]>0);eq(last.startPoint[4],0)
        eq(last.endPoint[3],0);eq(last.endPoint[4],0)
        local w,h=A.WindowScreen()
        panel.GetCenter=function()return w*.25,h*.7 end
        panel:GetScript("OnDragStart")(panel);check(panel.dragging)
        panel:GetScript("OnDragStop")(panel);check(not panel.dragging)
        local saved=A.WindowState("mageRequest");eq(saved.x,.25);eq(saved.y,.7)
        g.click("decline");R.panel=nil
        g.chat("LF port to Darn","Bryn");panel=R.panel
        eq(panel.point[1],"CENTER");eq(panel.point[4],w*.25);eq(panel.point[5],h*.7)
        A.options.glow=false;A.RefreshPromptGlow(panel);check(not panel.promptGlow:IsShown())
        A.options.glow=true;A.RefreshPromptGlow(panel);check(panel.promptGlow:IsShown())
        A.ResetWindows();eq(saved.x,nil);eq(panel.point[1],"TOP")
    end)
end)

T.test("Mage alert animates its heading and service while preserving the pickup warning and chat text",function()
    withChat(function(g)
        A.options.glow=true;R:Configure()
        local message="LF port to Darn"
        g.chat(message,"Bryn")
        local panel=R.panel
        local glow=panel.promptGlow
        local warning="  ·  "..A.WarningText("Pickup unconfirmed")
        local first=panel.title:GetText()
        eq(T.plain(first),"Mage request  ·  Portal  ·  Pickup unconfirmed")
        eq(first:sub(-#warning),warning)
        check(first:find("·|r",1,true));check(first:find("|cff%x%x%x%x%x%xl|r"))
        T.advance(1);glow:GetScript("OnUpdate")(glow,.1)
        local second=panel.title:GetText()
        check(first~=second);eq(T.plain(first),T.plain(second));eq(second:sub(-#warning),warning)
        eq(panel.sender:GetText(),"Bryn");eq(panel.message:GetText(),message)
        A.options.glow=false;A.RefreshPromptGlow(panel)
        eq(panel.title:GetText(),"Mage request  ·  Portal"..warning)
        A.options.glow=true;A.RefreshPromptGlow(panel)
        check(panel.title:GetText()~=T.plain(panel.title:GetText()))
        g.chat("LF mage water","Alia");g.click("decline")
        eq(T.plain(panel.title:GetText()),"Mage request  ·  Water");eq(panel.sender:GetText(),"Alia")
    end)
end)

T.test("Mage city filters use a stated in-city pickup for portals, food, and water",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind")
        local requests={
            "LF port to SW in IF", "LF port to Darn (in IF)", "In Ironforge, need a port to Darn",
            "Looking to buy a portal to Stormwind, currently in IF", "LF mage water in IF",
            "LF mage food at Ironforge", "Need water from a mage in IF", "LF water in IF",
        }
        for _,text in ipairs(requests) do
            g.chat(text);check(not R.current,text)
        end
        eq(#R.recent,0);eq(#R.pending,0)
        g.chat("LF port to IF in SW");eq(R.current.origin,"Stormwind");g.click("decline")
        g.chat("I am looking for a port to the AH in Stormwind","Dee");eq(R.current.sender,"Dee")
        eq(R.current.origin,nil);check(R.panel.title:GetText():find("Pickup unconfirmed",1,true));g.click("decline")
        g.chat("LF mage water if possible","Bryn");eq(R.current.kind,"Water");g.click("decline")
        R:SetOrigin("Ironforge")
        for i,text in ipairs(requests) do
            g.chat(text,"Requester"..i);check(R.current,text);eq(R.current.origin,"Ironforge");g.click("decline")
        end
        R:SetOrigin("Any city");g.chat("LF mage water in IF","Ena");check(R.current)
        g.chat("Need mage food in IF","Fay");g.chat("LF mage water in SW","Gia")
        R:SetOrigin("Stormwind");eq(R.current.sender,"Gia");eq(#R.pending,0)
        eq(#g.invites,0)
    end)
end)

T.test("Alliance Mage chat distinguishes portal destinations from pickup cities before reserving an alert",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind")
        for _,message in ipairs({"LF portal to Dalaran", "LF port from Stormwind to Dalaran",
            "WTB portal to Dala from SW", "Need port SW -> Dal", "WTB Dalaran port in SW",
            "WTB port Dalaran please", "LF port to Theramore (in SW)", "LF port to Orgrimmar in SW",
            "LF port to Shattrath, I'm in SW", "Can anyone port me to Dalaran?", "WTB a portal to Darnassusville",
            "LF portal for Dalaran", "LF a port to go to Dalaran", "I need to get to Dalaran, can anyone port me?"}) do
            g.chat(message);check(not R.current,message)
        end
        eq(#R.pending,0);eq(#R.recent,0)
        for i,message in ipairs({"LF port to Stormwind","WTB portal SW -> IF","Need a Darnassus portal",
            "WTB Darn port from SW","LF portal","Can someone port me?","LF water in SW",
            "WTB IF portal, happy to tip","LF port to go to SW","LF portal for me","LF Darn portal for 2g"}) do
            g.chat(message,i==1 and "Alia" or "Buyer"..i);check(R.current,message);g.click("decline")
        end
        R:SetOrigin("Any city")
        g.chat("LF portal from Dalaran to Stormwind","Traveler");check(R.current);g.click("decline")
        g.chat("LF portal from Stormwind to Dalaran","TravelerTwo");check(not R.current)
    end)
end)

T.test("Horde Mage portal alerts use Horde destinations with the same pickup rules",function()
    withChat(function(g)
        g.faction="Horde";R:Configure()
        for _,message in ipairs({"WTB portal to Dalaran","LF port from Org to Ironforge","LF mage port SW"}) do
            g.chat(message);check(not R.current,message)
        end
        for i,message in ipairs({"WTB port to TB","LF UC portal","Need a port to Orgrimmar"}) do
            g.chat(message,"Buyer"..i);check(R.current,message);g.click("decline")
        end
    end)
end)

T.test("destination-only portal requests from trade chat stay actionable with a pickup city selected",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind")
        local first,second="WTB port to Darn","wtb port to darnasus"
        g.chat(first,"Mud Dotz");g.chat(second,"Nyana Wyndrunner")
        eq(R.current.message,first);eq(R.current.origin,nil);eq(#R.pending,1)
        check(R.panel.title:GetText():find("Pickup unconfirmed",1,true))
        R:SetOrigin("Ironforge");eq(R.current.message,first);eq(#R.pending,1)
        R:SetOrigin("Stormwind");g.click("decline");eq(#g.invites,0)
        eq(R.panel.message:GetText(),second);check(R.panel.title:GetText():find("Pickup unconfirmed",1,true))
        g.click("invite");eq(#g.invites,1);eq(g.invites[1],"Nyana Wyndrunner")
        g.chat("wtb port to darnasus in IF","Alia");check(not R.current)
        g.chat("WTB port to SW in darnasus","Bryn");check(not R.current)
        g.chat("WTB port to IF in SW","Dee");eq(R.current.origin,"Stormwind")
        check(not R.panel.title:GetText():find("Pickup unconfirmed",1,true))
    end)
end)

T.test("the tipped SW to Darn Trade request opens the correct mage popup",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind");R:SetKeepInvite(true)
        local message="LF Mage port from SW to Darn tipping 2g pst!"
        g.chat(message,"Yt Xmikegttv","CHAT_MSG_CHANNEL")
        check(R.current and R.panel:IsShown());eq(R.current.origin,"Stormwind")
        eq(R.current.destination,"Darnassus");eq(R.panel.message:GetText(),message)
        eq(#g.invites,0)
    end)
end)

T.test("a fresh Stormwind request can alert after its unanswered popup but a decline still suppresses repeats",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind");R:SetKeepInvite(true)
        local text="LF Mage port from SW to Darn tipping 2g pst!"
        g.chat(text,"Customer");local first=R.current
        T.advance(10);g.chat(text,"Customer");eq(R.current,first);eq(#R.pending,0)
        T.advance(10);g.timers[1].fn();check(not R.current)
        g.chat(text,"Customer");check(R.current and R.current~=first);eq(R.current.destination,"Darnassus")
        g.click("decline");T.advance(21);g.chat(text,"Customer");check(not R.current);eq(#g.invites,0)
    end)
end)

T.test("short tipped routes distinguish Stormwind customers from other pickups and portal advertisements",function()
    withChat(function(g)
        R:Configure();R:SetOrigin("Stormwind")
        for _,text in ipairs({"Mage portal from IF to Darn tipping 2g pst!",
            "Mage port from SW to Dalaran tipping 2g","Mage port from SW to Darn 2g pst",
            "Mage port from SW to Darn for 2g, anyone interested?", "WTS mage port from SW to Darn, 2g",
            "WTB port to Darn out of IF"}) do
            g.chat(text);check(not R.current,text)
        end
        for i,text in ipairs({"Mage portal from SW to Darn tipping 2g pst!", "Tipping 2g for a portal from SW to Darn",
            "Mage port from Stormwind to Darnassus?", "WTB portal to Darn out of SW"}) do
            g.chat(text,"Buyer"..i);check(R.current,text);eq(R.current.origin,"Stormwind")
            eq(R.current.destination,"Darnassus");g.click("decline")
        end
        eq(#g.invites,0)
    end)
end)
