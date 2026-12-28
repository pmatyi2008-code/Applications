const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('homelab', {
 call: async (method,args={}) => { const result=await ipcRenderer.invoke('homelab:call',method,args); if(!result.ok)throw new Error(result.error); return result.data; },
 on: (callback) => {const listener=(_event,data)=>callback(data);ipcRenderer.on('homelab:event',listener);return ()=>ipcRenderer.removeListener('homelab:event',listener);}
});
