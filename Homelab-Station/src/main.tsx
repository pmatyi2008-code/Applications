import {Component,type ReactNode} from 'react';
import ReactDOM from 'react-dom/client';
import App from './App';
import './styles.css';
class ErrorBoundary extends Component<{children:ReactNode},{failed:boolean}> {
 state={failed:false};
 static getDerivedStateFromError(){return {failed:true};}
 render(){if(this.state.failed)return <div className="empty" style={{height:'100vh'}}><h1>The surface hit an unexpected error.</h1><p>You can continue to reload this application. Check the status of operations started on servers afterwards.</p><button className="primary" onClick={()=>location.reload()}>Reload Window</button></div>;return this.props.children;}
}
ReactDOM.createRoot(document.getElementById('root')!).render(<ErrorBoundary><App/></ErrorBoundary>);
