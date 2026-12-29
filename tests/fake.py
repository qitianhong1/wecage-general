# Stand-in for DeepSeek: the key picks the answer.
import json,http.server,base64
n={}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_POST(s):
        q=json.loads(s.rfile.read(int(s.headers['Content-Length']))); k=s.headers['Authorization'][7:]; n[k]=n.get(k,0)+1
        if k=='real': __import__('time').sleep(3); k='auto' # as long as the real one takes
        if k=='slow':
            if n[k]==1 or ('卡住' in q['messages'][1]['content'][-1]['text'] and not n.get('hung')):
                n['hung']=n[k]>1
                print('slow: only blanks',flush=True); s.send_response(200); s.end_headers()
                try:
                    for _ in range(60): s.wfile.write(b'\n'); s.wfile.flush(); __import__('time').sleep(1)
                except OSError: print('slow: given up by the app',flush=True)
                return
            print('slow: next',q['thinking']['type'],flush=True); k='auto'
        if k=='good':
            u=q['messages'][1]['content']; img=base64.b64decode(u[0]['image_url']['url'].split(',')[1]); print('parts',[x['type'] for x in u],'|',u[-1]['text'][:70].replace('\n',' / '))
            print('request',s.path,{a:b for a,b in q.items() if a!='messages'},'png',img[:4]==b'\x89PNG',len(img),'json word','json' in u[-1]['text'],flush=True)
        if q.get('tools'): # the web search: DeepSeek refuses it together with JSON answers
            good=q['tools']==[{'type':'deepseek_web_search'}] and 'response_format' not in q and q['thinking']['type']=='disabled'
            print('   search',good,q['messages'][1]['content'].replace('\n',' / '),flush=True)
            b=json.dumps({"choices":[{"message":{"content":"南京今天阴，\n**0 到 10 度**[1]，不下雨" if good and '查不到' not in q['messages'][1]['content'] else ""}}]}).encode()
            s.send_response(200 if good else 400); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b); return
        if k=='auto': # answers by what the newest lines say
            t=q['messages'][1]['content'][-1]['text']; l=[x for x in t.split('\n') if x.startswith('[')]; last=l[-1] if l else ''
            n['asked']=n.get('asked',0)+1; print('ask',n['asked'],'think' if q['thinking']['type']=='enabled' else 'fast',q['messages'][1]['content'][0]['image_url']['url'][:15],last,'| first' if '第一次看' in t else '','| before %d'%len([x for x in t.split('更早读过的文字')[1].split('识别出的文字')[0].split('\n') if x.startswith('[')]) if '更早读过' in t else '','| date' if '现在是 20' in t else 'NO DATE','| owed' if '没来得及' in t else '','| join' if '最近大约 15 条' in q['messages'][0]['content'] else '',flush=True)
            big='点开后的大图' in t; t=t if not big else q['messages'][1]['content'][-3]['text']; told=t.split('已经回过：')[1].split('截图共')[0] if '已经回过：' in t else t.split('正要发出：')[1].split('截图共')[0] if '正要发出：' in t else ''
            body=t.split('识别出的文字：')[-1]; ats=[]
            for x in body.split('\n'):
                x=x.replace(' ','')
                if x.startswith('[偏左]') and '冒冒' in x and x[4:] not in told.replace(' ','') and x[4:] not in ats: ats.append(x[4:])
            rules=q['messages'][0]['content']
            def rep(x): return {"to":x,"text":"","lookup":x,"sensitive":False,"at":True} if '天气' in x and '你不能上网' not in rules else {"to":x,"at":'冒冒' in x,"text":'不清楚' if '天气' in x else '看 https://a.b/c' if '网址' in x else "回复%s"%x.split("冒冒")[-1],"sensitive":'退款' in x}
            print('   pictures',len([x for x in q['messages'][1]['content'] if x['type']=='image_url']),'big' if big else '','numbered' if '旁边标了红色' in t else '',flush=True)
            follow=[x for y in t.split('\n') if y.startswith('刚聊过的人：') for x in y[6:].split('、')]
            print('   follow',follow,'rule' if '再加上 "follow"' in rules else '',flush=True)
            r={"replies":[rep(x) for x in ats] or ([] if '偏右' in last or last[4:] in told or not last else [rep(last[4:])]),"reason":"测试"}
            who={}; prev='' # the line above a message is the sender's name
            for x in body.split('\n'):
                if x.startswith('['): who[x[4:].replace(' ','')]=prev; prev=x[4:].strip()
            for x in r['replies']:
                n_=who.get(x['to'].replace(' ',''),'')
                if n_.startswith('老'): x['to']=n_+'：'+x['to']; x['follow']=not x['at']
            for x in r['replies']:
                if '表格' in x['to']: x['text']='这个我发不了' if '骗人' in str(q['messages'][-1]['content']) and '嘴硬' not in x['to'] else '在弄了，马上发你'
                if '看图' in x['to']: x.update(image=0 if big else 1,text='看清了' if big else '看不清')
            print('   ->',[(x['to'],x['text']) for x in r['replies']],flush=True)
            b=json.dumps({"usage":{"total_tokens":1500},"choices":[{"message":{"content":json.dumps(r)}}]}).encode()
            s.send_response(200); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b); return
        code={'k401':401,'k402':402,'k429':429,'k503':503,'k418':418}.get(k,200)
        c={"replies":[{"to":"张三：今天能发货吗","text":"我查一下，稍等","sensitive":False}],"reason":"还没人回"}
        t=json.dumps(c,ensure_ascii=False)
        if k=='blank' or (k=='blank1' and n[k]==1): t='     '
        if k=='cut': t=t[:30]
        if k=='empty': t=json.dumps({"replies":[{"to":"x","text":" "}]})
        b=json.dumps({"choices":[{"message":{"content":t}}]}).encode() if code==200 else b'{}'
        s.send_response(code); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
http.server.ThreadingHTTPServer(('127.0.0.1',int(__import__('sys').argv[1]) if len(__import__('sys').argv)>1 else 17899),H).serve_forever()
